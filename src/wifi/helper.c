/* wififix check: is the tweak in the Wi-Fi service? If not, the service is started again, for iOS can start it before tweaks are ready. Run at every boot and after installing.
 * wififix restart: start the service again, without asking. Wi-Fi is gone for a few seconds then. GPL-2.0-or-later, see LICENSE. */
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>
#define MARK "/var/run/wififix.pid"
static int wifid(void) {
    int q[] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0}, r = 0; size_t n = 0; if (sysctl(q, 4, NULL, &n, NULL, 0)) return 0;
    n += n / 4; struct kinfo_proc *p = malloc(n); if (!p) return 0; if (sysctl(q, 4, p, &n, NULL, 0)) n = 0;
    for (size_t i = 0; i < n / sizeof *p; i++) if (!strcmp(p[i].kp_proc.p_comm, "wifid")) r = p[i].kp_proc.p_pid;
    free(p); return r;
}
static int loaded(int pid) { char b[16] = ""; FILE *f = fopen(MARK, "r"); if (!f) return 0; if (!fgets(b, sizeof b, f)) b[0] = 0; fclose(f); return pid && atoi(b) == pid; }
static int again(void) { int old = wifid(); if (old && kill(old, SIGTERM)) { perror("wififix"); return 0; } for (int i = 0; i < 60; i++) { if (i == 20 && old && wifid() == old) kill(old, SIGKILL); usleep(250000); int p = wifid(); if (p && p != old) return p; } return 0; }
int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "restart")) return !again();
    if (argc != 2 || strcmp(argv[1], "check")) return 2;
    int p = 0; for (int i = 0; i < 80 && !(p = wifid()); i++) usleep(250000);
    for (int t = 0; t < 3; t++) { for (int i = 0; i < 20; i++) { if (loaded(wifid())) { puts("Wi-Fi Fix: on"); return 0; } usleep(250000); } if (t < 2) again(); }
    puts("Wi-Fi Fix: not on yet. Restart the phone, then run: wififix check"); return 1;
}
