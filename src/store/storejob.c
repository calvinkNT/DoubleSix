/* storejob on|off: has iOS start the Store's background service (itunesstored) with DoubleSix's tweak loader, as it does lsd.
 * DoubleSix gives every service /usr/lib/skeuse_tweaks.dylib, but that runs before CoreFoundation is ready and finds no tweaks (see tweak/apploader.c);
 * through libgmalloc.dylib it comes after. "off" puts Apple's file back as it was. */
#include <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#ifndef ROOT
#define ROOT ""
#endif
#define JOB ROOT "/System/Library/LaunchDaemons/com.apple.itunesstored.plist"
#define KEPT ROOT "/Library/DoubleSix/com.apple.itunesstored.plist"
#define NEW ROOT "/Library/DoubleSix/new"
static int put(const char *to, const unsigned char *b, long n) {
    int f = open(to, O_WRONLY | O_CREAT | O_TRUNC, 0644), ok = f >= 0 && write(f, b, n) == n && !fchmod(f, 0644) && !fsync(f);
    if (f >= 0 && close(f)) ok = 0;
    return ok;
}
int main(int argc, char **argv) {
    static unsigned char b[65536];
    if (argc != 2) return 2;
    if (!strcmp(argv[1], "off")) { if (access(KEPT, F_OK)) return 0; if (rename(KEPT, JOB)) { perror("storejob"); return 1; } rmdir(ROOT "/Library/DoubleSix"); return 0; }
    int f = open(JOB, O_RDONLY); long n = f < 0 ? -1 : read(f, b, sizeof b); if (f >= 0) close(f);
    if (n <= 0 || n == sizeof b) { fprintf(stderr, "storejob: cannot read the service's file\n"); return 1; }
    CFDataRef d = CFDataCreate(NULL, b, n); CFPropertyListFormat form = 0;
    CFMutableDictionaryRef p = d ? (CFMutableDictionaryRef)CFPropertyListCreateWithData(NULL, d, kCFPropertyListMutableContainersAndLeaves, &form, NULL) : NULL;
    if (!p || CFGetTypeID(p) != CFDictionaryGetTypeID()) { fprintf(stderr, "storejob: the service's file is not as expected\n"); return 1; }
    if (CFDictionaryContainsKey(p, CFSTR("EnvironmentVariables"))) return 0;          /* done before */
    const void *k = CFSTR("DYLD_INSERT_LIBRARIES"), *v = CFSTR("/usr/lib/libgmalloc.dylib");
    CFDictionaryRef e = CFDictionaryCreate(NULL, &k, &v, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(p, CFSTR("EnvironmentVariables"), e);
    CFDataRef o = CFPropertyListCreateData(NULL, p, form, 0, NULL);
    mkdir(ROOT "/Library/DoubleSix", 0755);
    if (!o || !put(KEPT, b, n) || !put(NEW, CFDataGetBytePtr(o), CFDataGetLength(o)) || rename(NEW, JOB)) { perror("storejob"); unlink(NEW); unlink(KEPT); return 1; }
    return 0;
}
