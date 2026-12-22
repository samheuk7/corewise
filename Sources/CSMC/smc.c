// AppleSMC user client bridge (Intel / T2 Mac)
#include "smc.h"
#include <IOKit/IOKitLib.h>
#include <string.h>

#define KERNEL_INDEX_SMC 2
#define SMC_CMD_READ_BYTES 5
#define SMC_CMD_WRITE_BYTES 6
#define SMC_CMD_READ_INDEX 8
#define SMC_CMD_READ_KEYINFO 9

typedef struct { char major, minor, build, reserved[1]; uint16_t release; } vers_t;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } plimit_t;
typedef struct { uint32_t dataSize, dataType; char dataAttributes; } keyinfo_t;
typedef struct {
    uint32_t key; vers_t vers; plimit_t pLimitData; keyinfo_t keyInfo;
    char result, status, data8; uint32_t data32; uint8_t bytes[32];
} smc_param_t;

static io_connect_t conn = 0;

static uint32_t k2u(const char *s) {
    return ((uint32_t)(uint8_t)s[0] << 24) | ((uint32_t)(uint8_t)s[1] << 16) |
           ((uint32_t)(uint8_t)s[2] << 8) | (uint32_t)(uint8_t)s[3];
}
static void u2k(uint32_t v, char out[5]) {
    out[0] = (char)(v >> 24); out[1] = (char)(v >> 16); out[2] = (char)(v >> 8); out[3] = (char)v; out[4] = 0;
}

int smc_open(void) {
    if (conn) return 0;
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc) return -1;
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &conn);
    IOObjectRelease(svc);
    return kr == KERN_SUCCESS ? 0 : (int)kr;
}

void smc_close(void) { if (conn) { IOServiceClose(conn); conn = 0; } }

static kern_return_t call(smc_param_t *in, smc_param_t *out) {
    size_t outSize = sizeof(smc_param_t);
    return IOConnectCallStructMethod(conn, KERNEL_INDEX_SMC, in, sizeof(smc_param_t), out, &outSize);
}

static int keyinfo(uint32_t key, keyinfo_t *info) {
    smc_param_t in = {0}, out = {0};
    in.key = key; in.data8 = SMC_CMD_READ_KEYINFO;
    kern_return_t kr = call(&in, &out);
    if (kr != KERN_SUCCESS) return (int)kr;
    if (out.result != 0) return 132;
    *info = out.keyInfo;
    return 0;
}

/* 키 정보(자료형·크기)는 바뀌지 않으므로 한 번 물어본 키는 기억해 둠.
   읽기·쓰기마다 SMC에 두 번(키 정보 + 값) 묻던 것을 한 번으로 줄임. 호출하는 쪽(SMC.swift)이 잠금을 잡음. */
#define KI_CACHE 512
static struct { uint32_t key; keyinfo_t info; } ki_cache[KI_CACHE];

static int keyinfo_cached(uint32_t key, keyinfo_t *info) {
    uint32_t h = (key * 2654435761u) & (KI_CACHE - 1);
    for (uint32_t i = 0; i < KI_CACHE; i++) {
        uint32_t j = (h + i) & (KI_CACHE - 1);
        if (ki_cache[j].key == key) { *info = ki_cache[j].info; return 0; }
        if (ki_cache[j].key == 0) {
            int r = keyinfo(key, info);
            if (r == 0 && key != 0) { ki_cache[j].key = key; ki_cache[j].info = *info; }
            return r;
        }
    }
    return keyinfo(key, info);   /* 가득 차면 캐시 없이 */
}

int smc_read(const char *key, smc_val_t *val) {
    if (smc_open() != 0) return -1;
    memset(val, 0, sizeof(*val));
    strncpy(val->key, key, 4);
    uint32_t k = k2u(key);
    keyinfo_t info;
    int r = keyinfo_cached(k, &info);
    if (r) return r;
    smc_param_t in = {0}, out = {0};
    in.key = k; in.keyInfo.dataSize = info.dataSize; in.data8 = SMC_CMD_READ_BYTES;
    kern_return_t kr = call(&in, &out);
    if (kr != KERN_SUCCESS) return (int)kr;
    if (out.result != 0) return (int)(uint8_t)out.result;
    val->size = info.dataSize > 32 ? 32 : info.dataSize;
    u2k(info.dataType, val->type);
    memcpy(val->bytes, out.bytes, val->size);
    return 0;
}

int smc_write(const char *key, const uint8_t *bytes, uint32_t size) {
    if (smc_open() != 0) return -1;
    uint32_t k = k2u(key);
    keyinfo_t info;
    int r = keyinfo_cached(k, &info);
    if (r) return r;
    if (info.dataSize != size) return -2;
    smc_param_t in = {0}, out = {0};
    in.key = k; in.data8 = SMC_CMD_WRITE_BYTES; in.keyInfo.dataSize = size;
    memcpy(in.bytes, bytes, size);
    kern_return_t kr = call(&in, &out);
    if (kr != KERN_SUCCESS) return (int)kr;
    return out.result == 0 ? 0 : (int)(uint8_t)out.result;
}

uint32_t smc_key_count(void) {
    smc_val_t v;
    if (smc_read("#KEY", &v) != 0) return 0;
    return ((uint32_t)v.bytes[0] << 24) | ((uint32_t)v.bytes[1] << 16) | ((uint32_t)v.bytes[2] << 8) | v.bytes[3];
}

int smc_key_at(uint32_t index, char out[5]) {
    if (smc_open() != 0) return -1;
    smc_param_t in = {0}, o = {0};
    in.data8 = SMC_CMD_READ_INDEX; in.data32 = index;
    kern_return_t kr = call(&in, &o);
    if (kr != KERN_SUCCESS) return (int)kr;
    u2k(o.key, out);
    return 0;
}
