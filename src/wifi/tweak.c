/* Wi-Fi Fix for iOS 6 and 7. GPL-2.0-or-later, see LICENSE.
 * A network lists the logins ("AKMs") it takes: 1 = 802.1X, 2 = password (WPA2), 3 and 4 = the same with 802.11r, 5 and 6 = with SHA-256, 8 = WPA3.
 * iOS 6 and 7 know 1 to 4, but its Wi-Fi service, wifid, takes the highest number there is. A WPA2/WPA3 network says {2, 8}: wifid picks 8, does not know it and gives up.
 * This is loaded into wifid and takes out of each list what they do not know, as wifid stores it. A list without any login it knows stays as it is: refused, as before.
 * The way in is wifid's own pointers to CoreFoundation's CFDictionarySetValue and CFDictionaryAddValue: no address of a certain iOS version, and no other program's calls. */
#include <CoreFoundation/CoreFoundation.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifdef __LP64__
typedef struct mach_header_64 Head; typedef struct segment_command_64 Seg; typedef struct section_64 Sect; typedef struct nlist_64 Sym;
#define SEG LC_SEGMENT_64
#else
typedef struct mach_header Head; typedef struct segment_command Seg; typedef struct section Sect; typedef struct nlist Sym;
#define SEG LC_SEGMENT
#endif
#ifndef MARK
#define MARK "/var/run/wififix.pid"
#endif
typedef void (*Store)(CFMutableDictionaryRef, const void *, const void *);

static int number(CFTypeRef n) { int v = 0; return n && CFGetTypeID(n) == CFNumberGetTypeID() && CFNumberGetValue(n, kCFNumberIntType, &v) ? v : 0; }
/* The list without the logins over `most`, or NULL if nothing has to change. The caller releases it. */
CFArrayRef wififix_list(CFTypeRef a, int most) {
    if (!a || CFGetTypeID(a) != CFArrayGetTypeID()) return NULL;
    CFIndex n = CFArrayGetCount(a), keep = 0; for (CFIndex i = 0; i < n; i++) { int v = number(CFArrayGetValueAtIndex(a, i)); keep += v >= 1 && v <= most; }
    if (!keep || keep == n) return NULL;
    CFMutableArrayRef r = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks); if (!r) return NULL;
    for (CFIndex i = 0; i < n; i++) { CFTypeRef x = CFArrayGetValueAtIndex(a, i); int v = number(x); if (v >= 1 && v <= most) CFArrayAppendValue(r, x); }
    return r;
}
static uintptr_t keys, keysend;   /* wifid's constant strings: other keys may not be objects at all */
static int is(const void *key, CFStringRef s) { return (uintptr_t)key >= keys && (uintptr_t)key < keysend && CFEqual(key, s); }
static void store(Store apple, CFMutableDictionaryRef d, const void *key, const void *value) {
    if (is(key, CFSTR("IE_KEY_RSN_AUTHSELS"))) { CFArrayRef r = wififix_list(value, 4); apple(d, key, r ? r : value); if (r) CFRelease(r); return; }
    /* Just before it joins, wifid notes whether this phone does 802.11r. If not, those logins go too: it would mix up the two kinds. */
    if (is(key, CFSTR("FT_ENABLED")) && value == (const void *)kCFBooleanFalse) {
        CFTypeRef e = CFDictionaryGetValue(d, CFSTR("RSN_IE"));
        CFArrayRef r = e && CFGetTypeID(e) == CFDictionaryGetTypeID() ? wififix_list(CFDictionaryGetValue(e, CFSTR("IE_KEY_RSN_AUTHSELS")), 2) : NULL;
        CFMutableDictionaryRef c = r ? CFDictionaryCreateMutableCopy(NULL, 0, e) : NULL;
        if (c) { CFDictionarySetValue(c, CFSTR("IE_KEY_RSN_AUTHSELS"), r); CFDictionarySetValue(d, CFSTR("RSN_IE"), c); CFRelease(c); }
        if (r) CFRelease(r);
    }
    apple(d, key, value);
}
static void set(CFMutableDictionaryRef d, const void *k, const void *v) { store(CFDictionarySetValue, d, k, v); }
static void add(CFMutableDictionaryRef d, const void *k, const void *v) { store(CFDictionaryAddValue, d, k, v); }

static int point(const Head *h, intptr_t slide) {   /* turns the program's pointers to the two functions to ours. How many it found */
    const Seg *link = NULL; const struct symtab_command *st = NULL; const struct dysymtab_command *dy = NULL; const struct load_command *c = (const void *)(h + 1); int found = 0;
    for (uint32_t i = 0; i < h->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd == SEG && !strcmp(((const Seg *)c)->segname, SEG_LINKEDIT)) link = (const void *)c;
        if (c->cmd == LC_SYMTAB) st = (const void *)c;
        if (c->cmd == LC_DYSYMTAB) dy = (const void *)c;
    }
    if (!link || !st || !dy) return 0;
    const char *base = (const char *)(slide + (intptr_t)link->vmaddr - (intptr_t)link->fileoff), *names = base + st->stroff; const Sym *syms = (const void *)(base + st->symoff); const uint32_t *ind = (const void *)(base + dy->indirectsymoff);
    c = (const void *)(h + 1);
    for (uint32_t i = 0; i < h->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd != SEG) continue;
        const Seg *g = (const void *)c; const Sect *s = (const void *)(g + 1);
        for (uint32_t k = 0; k < g->nsects; k++, s++) {
            uint32_t t = s->flags & SECTION_TYPE; if (t != S_LAZY_SYMBOL_POINTERS && t != S_NON_LAZY_SYMBOL_POINTERS) continue;
            void **p = (void **)(slide + (intptr_t)s->addr);
            for (uint32_t j = 0; j < s->size / sizeof *p; j++) {
                uint32_t x = ind[s->reserved1 + j]; if (x >= st->nsyms) continue;   /* a symbol of its own */
                const char *n = names + syms[x].n_un.n_strx;
                if (!strcmp(n, "_CFDictionarySetValue")) { p[j] = (void *)set; found++; } else if (!strcmp(n, "_CFDictionaryAddValue")) { p[j] = (void *)add; found++; }
            }
        }
    }
    return found;
}
__attribute__((constructor)) static void start(void) {
    const Head *h = (const void *)_dyld_get_image_header(0); intptr_t slide = _dyld_get_image_vmaddr_slide(0); const char *me = _dyld_get_image_name(0), *b = me ? strrchr(me, '/') : NULL;
    if (!h || !b || strcmp(b + 1, NAME)) return;
    const Sect *s = NULL; const struct load_command *c = (const void *)(h + 1);
    for (uint32_t i = 0; i < h->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) if (c->cmd == SEG) { const Seg *g = (const void *)c; for (uint32_t k = 0; k < g->nsects; k++) if (!strncmp(((const Sect *)(g + 1))[k].sectname, "__cfstring", 16)) s = (const Sect *)(g + 1) + k; }
    if (!s) return;
    keys = slide + s->addr; keysend = keys + s->size;
    if (!point(h, slide)) return;
    char t[16]; int f = open(MARK, O_WRONLY | O_CREAT | O_TRUNC, 0644), n = snprintf(t, sizeof t, "%d", (int)getpid()); if (f >= 0) { if (write(f, t, n) != n) unlink(MARK); close(f); }
}
