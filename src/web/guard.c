// guard.c: the log. When the engine crashes or hangs on a phone nobody can look into, the log must say where.
// GPL-2.0-or-later, see LICENSE
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <sys/ucontext.h>
#include <unistd.h>
#include <mach-o/getsect.h>
const char *stage = "starting"; static thread_t mainthread; static volatile int beat; static double t0;
static double now(void) { struct timeval t; gettimeofday(&t, 0); return t.tv_sec + t.tv_usec / 1e6; }
void say(const char *f, ...) { char b[2048]; int n = snprintf(b, 32, "%7.2f ", t0 ? now() - t0 : 0); va_list a; va_start(a, f); n += vsnprintf(b + n, sizeof b - n - 1, f, a); va_end(a); if (n > (int)sizeof b - 2) n = sizeof b - 2; b[n++] = '\n'; write(2, b, n); }
static void frame(int i, uintptr_t a) { Dl_info d; if (a && dladdr((void *)a, &d) && d.dli_fname) { const char *n = strrchr(d.dli_fname, '/'); say("  %2d %s %s+%#lx (%#lx)", i, n ? n + 1 : d.dli_fname, d.dli_sname ? d.dli_sname : "?", (long)(a - (uintptr_t)(d.dli_saddr ? d.dli_saddr : d.dli_fbase)), (long)(a - (uintptr_t)d.dli_fbase)); } else say("  %2d %#lx", i, (long)a); }
static int peek(uintptr_t a, void *o, size_t n) { vm_size_t g = 0; return !a || a & 7 || vm_read_overwrite(mach_task_self(), a, n, (vm_address_t)o, &g) || g != n; }
static void walk(uintptr_t pc, uintptr_t lr, uintptr_t fp) { frame(0, pc); frame(1, lr); uintptr_t f[2]; for (int i = 2; i < 40 && !peek(fp, f, 16) && f[1]; i++) { frame(i, f[1]); if (f[0] <= fp) break; fp = f[0]; } }
// what Apple's libraries leave behind when they stop a program
static void last_words(void) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        unsigned long z = 0; const struct mach_header_64 *h = (void *)_dyld_get_image_header(i); uint64_t *c = (void *)getsectiondata(h, "__DATA", "__crash_info", &z); uintptr_t v[3]; char b[256];
        if (!c || z < 32 || peek((uintptr_t)c, v, 24)) continue;
        for (int k = 1; k < 3; k++) { vm_size_t g = 0; if (v[k] && !vm_read_overwrite(mach_task_self(), v[k], 200, (vm_address_t)b, &g)) { b[200] = 0; const char *n = strrchr(_dyld_get_image_name(i), '/'); say("  %s says: %s", n ? n + 1 : "?", b); } }
    }
}
static void onsig(int s, siginfo_t *i, void *u) {
    static volatile int once; if (__sync_lock_test_and_set(&once, 1)) _exit(70);
    ucontext_t *c = u; say("CRASH: signal %d, address %p, while %s%s", s, i->si_addr, stage, mach_thread_self() == mainthread ? "" : ", in another thread");
    if (c && c->uc_mcontext) { __typeof__(c->uc_mcontext->__ss) *r = &c->uc_mcontext->__ss; walk(r->__pc, r->__lr, r->__fp); }
    last_words(); _exit(70);
}
void alive(void) { beat++; }
static void *watch(void *x) {
    int last = -1, still = 0, said = 0;
    for (;;) {
        sleep(1); if (beat != last) { if (said) say("it goes on"); last = beat; still = said = 0; continue; }
        if (++still != 8 && still != 30) continue;
        arm_thread_state64_t r; mach_msg_type_number_t n = ARM_THREAD_STATE64_COUNT; said = 1; say("STUCK for %d s, while %s", still, stage);
        if (!thread_suspend(mainthread)) { int e = thread_get_state(mainthread, ARM_THREAD_STATE64, (thread_state_t)&r, &n); thread_resume(mainthread); if (!e) walk(r.__pc, r.__lr, r.__fp); }
    }
    return 0;
}
void guards(void) {
    t0 = now(); mainthread = mach_thread_self(); static char alt[65536]; stack_t k = {.ss_sp = alt, .ss_size = sizeof alt}; sigaltstack(&k, 0);
    struct sigaction a; memset(&a, 0, sizeof a); a.sa_sigaction = onsig; a.sa_flags = SA_SIGINFO | SA_ONSTACK; int l[] = {SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE, SIGSYS}; for (int i = 0; i < 7; i++) sigaction(l[i], &a, 0);
    signal(SIGPIPE, SIG_IGN); pthread_t t; pthread_create(&t, 0, watch, 0); pthread_detach(t);
}
