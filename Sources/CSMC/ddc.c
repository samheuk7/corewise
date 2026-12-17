#include "ddc.h"
#include <IOKit/IOKitLib.h>
#include <IOKit/i2c/IOI2CInterface.h>
#include <IOKit/graphics/IOGraphicsLib.h>
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <string.h>
#include <unistd.h>

#if defined(__x86_64__)
// ---------- Intel: 디스플레이 ID ↔ IOFramebuffer 매칭 ----------
static uint32_t num(CFDictionaryRef d, CFStringRef k) {
    CFNumberRef n = CFDictionaryGetValue(d, k); uint32_t v = 0;
    if (n) CFNumberGetValue(n, kCFNumberSInt32Type, &v);
    return v;
}

static io_service_t framebuffer_for(CGDirectDisplayID display) {
    uint32_t vendor = CGDisplayVendorNumber(display), model = CGDisplayModelNumber(display), serial = CGDisplaySerialNumber(display);
    io_iterator_t it; io_service_t found = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(IOFRAMEBUFFER_CONFORMSTO), &it) != KERN_SUCCESS) return 0;
    io_service_t fb;
    while (!found && (fb = IOIteratorNext(it))) {
        io_iterator_t kids;
        if (IORegistryEntryGetChildIterator(fb, kIOServicePlane, &kids) == KERN_SUCCESS) {
            io_service_t k;
            while ((k = IOIteratorNext(kids))) {
                if (IOObjectConformsTo(k, "IODisplayConnect")) {
                    CFDictionaryRef info = IODisplayCreateInfoDictionary(k, kIODisplayOnlyPreferredName);
                    if (info) {
                        if (num(info, CFSTR(kDisplayVendorID)) == vendor && num(info, CFSTR(kDisplayProductID)) == model &&
                            (serial == 0 || num(info, CFSTR(kDisplaySerialNumber)) == serial)) { found = fb; IOObjectRetain(fb); }
                        CFRelease(info);
                    }
                }
                IOObjectRelease(k);
            }
            IOObjectRelease(kids);
        }
        IOObjectRelease(fb);
    }
    IOObjectRelease(it);
    return found;
}

static bool i2c_request(io_service_t fb, IOI2CRequest *req) {
    IOItemCount buses = 0;
    if (IOFBGetI2CInterfaceCount(fb, &buses) != KERN_SUCCESS) return false;
    for (IOOptionBits bus = 0; bus < buses; bus++) {
        io_service_t iface;
        if (IOFBCopyI2CInterfaceForBus(fb, bus, &iface) != KERN_SUCCESS) continue;
        IOI2CConnectRef conn;
        bool ok = false;
        if (IOI2CInterfaceOpen(iface, kNilOptions, &conn) == KERN_SUCCESS) {
            ok = IOI2CSendRequest(conn, kNilOptions, req) == KERN_SUCCESS && req->result == KERN_SUCCESS;
            IOI2CInterfaceClose(conn, kNilOptions);
        }
        IOObjectRelease(iface);
        if (ok) return true;
    }
    return false;
}

static bool intel_write(CGDirectDisplayID d, uint8_t vcp, uint16_t value) {
    io_service_t fb = framebuffer_for(d);
    if (!fb) return false;
    uint8_t data[7] = {0x51, 0x84, 0x03, vcp, (uint8_t)(value >> 8), (uint8_t)value, 0};
    data[6] = 0x6E ^ data[0] ^ data[1] ^ data[2] ^ data[3] ^ data[4] ^ data[5];
    IOI2CRequest r; memset(&r, 0, sizeof r);
    r.commFlags = 0; r.sendAddress = 0x6E; r.sendTransactionType = kIOI2CSimpleTransactionType;
    r.sendBuffer = (vm_address_t)data; r.sendBytes = 7; r.replyTransactionType = kIOI2CNoTransactionType;
    bool ok = i2c_request(fb, &r);
    IOObjectRelease(fb);
    return ok;
}

static bool intel_read(CGDirectDisplayID d, uint8_t vcp, uint16_t *cur, uint16_t *max) {
    io_service_t fb = framebuffer_for(d);
    if (!fb) return false;
    uint8_t data[5] = {0x51, 0x82, 0x01, vcp, 0};
    data[4] = 0x6E ^ data[0] ^ data[1] ^ data[2] ^ data[3];
    uint8_t reply[11] = {0};
    IOI2CRequest r; memset(&r, 0, sizeof r);
    r.sendAddress = 0x6E; r.sendTransactionType = kIOI2CSimpleTransactionType;
    r.sendBuffer = (vm_address_t)data; r.sendBytes = 5;
    r.minReplyDelay = 30 * 1000 * 1000;
    r.replyAddress = 0x6F; r.replySubAddress = 0x51; r.replyTransactionType = kIOI2CDDCciReplyTransactionType;
    r.replyBuffer = (vm_address_t)reply; r.replyBytes = sizeof reply;
    bool ok = i2c_request(fb, &r);
    IOObjectRelease(fb);
    if (!ok || reply[2] != 0x02 || reply[3] != 0 || reply[4] != vcp) return false;
    *max = (uint16_t)(reply[6] << 8 | reply[7]); *cur = (uint16_t)(reply[8] << 8 | reply[9]);
    return true;
}
#endif

// ---------- Apple Silicon: IOAVService (비공개 API, 런타임 로드) ----------
typedef CFTypeRef IOAVServiceRef;
typedef IOAVServiceRef (*avcreate_t)(CFAllocatorRef, io_service_t);
typedef IOReturn (*avio_t)(IOAVServiceRef, uint32_t, uint32_t, void *, uint32_t);

static IOAVServiceRef av_service(int externalIndex) {
    static avcreate_t create;
    if (!create) create = (avcreate_t)dlsym(RTLD_DEFAULT, "IOAVServiceCreateWithService");
    if (!create) return NULL;
    io_iterator_t it; IOAVServiceRef out = NULL; int n = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &it) != KERN_SUCCESS) return NULL;
    io_service_t s;
    while ((s = IOIteratorNext(it))) {
        CFTypeRef loc = IORegistryEntryCreateCFProperty(s, CFSTR("Location"), kCFAllocatorDefault, 0);
        bool external = loc && CFGetTypeID(loc) == CFStringGetTypeID() && CFStringCompare(loc, CFSTR("External"), 0) == kCFCompareEqualTo;
        if (loc) CFRelease(loc);
        if (external && !out && n++ == externalIndex) out = create(kCFAllocatorDefault, s);
        IOObjectRelease(s);
    }
    IOObjectRelease(it);
    return out;
}

static bool av_write(int idx, uint8_t vcp, uint16_t value) {
    avio_t w = (avio_t)dlsym(RTLD_DEFAULT, "IOAVServiceWriteI2C");
    IOAVServiceRef svc = w ? av_service(idx) : NULL;
    if (!svc) return false;
    uint8_t p[6] = {0x84, 0x03, vcp, (uint8_t)(value >> 8), (uint8_t)value, 0};
    p[5] = 0x6E ^ 0x51 ^ p[0] ^ p[1] ^ p[2] ^ p[3] ^ p[4];
    bool ok = false;
    for (int i = 0; i < 2 && !ok; i++) { usleep(10000); ok = w(svc, 0x37, 0x51, p, sizeof p) == kIOReturnSuccess; }
    CFRelease(svc);
    return ok;
}

static bool av_read(int idx, uint8_t vcp, uint16_t *cur, uint16_t *max) {
    avio_t w = (avio_t)dlsym(RTLD_DEFAULT, "IOAVServiceWriteI2C"), r = (avio_t)dlsym(RTLD_DEFAULT, "IOAVServiceReadI2C");
    IOAVServiceRef svc = (w && r) ? av_service(idx) : NULL;
    if (!svc) return false;
    uint8_t p[4] = {0x82, 0x01, vcp, 0};
    p[3] = 0x6E ^ 0x51 ^ p[0] ^ p[1] ^ p[2];
    uint8_t reply[12] = {0};
    bool ok = w(svc, 0x37, 0x51, p, sizeof p) == kIOReturnSuccess;
    if (ok) { usleep(50000); ok = r(svc, 0x37, 0x51, reply, sizeof reply) == kIOReturnSuccess; }
    CFRelease(svc);
    // reply: [src, len, 0x02, result, vcp, type, maxH, maxL, curH, curL, chk]
    if (!ok || reply[2] != 0x02 || reply[3] != 0 || reply[4] != vcp) return false;
    *max = (uint16_t)(reply[6] << 8 | reply[7]); *cur = (uint16_t)(reply[8] << 8 | reply[9]);
    return true;
}

bool ddc_write(CGDirectDisplayID display, int externalIndex, uint8_t vcp, uint16_t value) {
#if defined(__x86_64__)
    return intel_write(display, vcp, value);
#else
    (void)display; return av_write(externalIndex, vcp, value);
#endif
}

bool ddc_read(CGDirectDisplayID display, int externalIndex, uint8_t vcp, uint16_t *current, uint16_t *max) {
#if defined(__x86_64__)
    return intel_read(display, vcp, current, max);
#else
    (void)display; return av_read(externalIndex, vcp, current, max);
#endif
}
