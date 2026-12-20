/*
 * CoreWiseTurbo.kext — Intel 터보 부스트 즉시 전환용 커널 확장
 *
 * 로드해도 터보 상태는 바꾸지 않고, sysctl 스위치 하나만 등록한다.
 *   kern.corewise_turbo_off = 1  → 모든 CPU의 IA32_MISC_ENABLE(0x1A0) bit 38 설정 (터보 끔)
 *   kern.corewise_turbo_off = 0  → bit 38 해제 (터보 켬)
 * 쓰기는 root만 가능 (CTLFLAG_ANYBODY 없음). 언로드 시 터보를 다시 켜고 스위치를 제거한다.
 *
 * MSR 비트와 mp_rendezvous_no_intrs 사용 방식은 nanoant/DisableTurboBoost.kext
 * (Copyright (c) 2012 Adam Strzelecki, MIT License)를 참고했다.
 */
#include <mach/mach_types.h>
#include <mach/kmod.h>
#include <libkern/libkern.h>
#include <sys/types.h>
#include <sys/errno.h>
#include <sys/sysctl.h>

#define CW_MSR_IA32_MISC_ENABLE 0x1a0
#define CW_TURBO_DISABLE_BIT    (1ULL << 38)

extern void mp_rendezvous_no_intrs(void (*action_func)(void *), void *arg);

static inline uint64_t cw_rdmsr(uint32_t msr) {
    uint32_t lo, hi;
    __asm__ volatile("rdmsr" : "=a"(lo), "=d"(hi) : "c"(msr));
    return ((uint64_t)hi << 32) | lo;
}

static inline void cw_wrmsr(uint32_t msr, uint64_t val) {
    __asm__ volatile("wrmsr" : : "c"(msr), "a"((uint32_t)val), "d"((uint32_t)(val >> 32)));
}

/* mp_rendezvous_no_intrs가 모든 논리 CPU에서 인터럽트를 끈 채 호출 */
static void cw_disable_tb(__unused void *arg) {
    cw_wrmsr(CW_MSR_IA32_MISC_ENABLE, cw_rdmsr(CW_MSR_IA32_MISC_ENABLE) | CW_TURBO_DISABLE_BIT);
}

static void cw_enable_tb(__unused void *arg) {
    cw_wrmsr(CW_MSR_IA32_MISC_ENABLE, cw_rdmsr(CW_MSR_IA32_MISC_ENABLE) & ~CW_TURBO_DISABLE_BIT);
}

static int cw_turbo_is_off(void) {
    return (cw_rdmsr(CW_MSR_IA32_MISC_ENABLE) & CW_TURBO_DISABLE_BIT) ? 1 : 0;
}

static int cw_sysctl_turbo_off SYSCTL_HANDLER_ARGS {
    int value = cw_turbo_is_off();
    int error = sysctl_handle_int(oidp, &value, 0, req);
    if (error || req->newptr == USER_ADDR_NULL) {
        return error;           /* 읽기만 한 경우 */
    }
    if (value != 0 && value != 1) {
        return EINVAL;
    }
    mp_rendezvous_no_intrs(value ? cw_disable_tb : cw_enable_tb, NULL);
    return 0;
}

SYSCTL_PROC(_kern, OID_AUTO, corewise_turbo_off,
            CTLTYPE_INT | CTLFLAG_RW | CTLFLAG_LOCKED,
            NULL, 0, cw_sysctl_turbo_off, "I",
            "CoreWise: 1 = Intel Turbo Boost off, 0 = on");

static kern_return_t cw_start(__unused kmod_info_t *ki, __unused void *d) {
    sysctl_register_oid(&sysctl__kern_corewise_turbo_off);
    printf("CoreWiseTurbo: loaded (turbo %s)\n", cw_turbo_is_off() ? "off" : "on");
    return KERN_SUCCESS;
}

static kern_return_t cw_stop(__unused kmod_info_t *ki, __unused void *d) {
    sysctl_unregister_oid(&sysctl__kern_corewise_turbo_off);
    mp_rendezvous_no_intrs(cw_enable_tb, NULL);   /* 내릴 때는 항상 터보를 원래대로 */
    printf("CoreWiseTurbo: unloaded (turbo restored)\n");
    return KERN_SUCCESS;
}

KMOD_EXPLICIT_DECL(local.corewise.turbo, "1.0.0", cw_start, cw_stop)
