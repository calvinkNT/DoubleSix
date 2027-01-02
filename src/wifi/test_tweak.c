/* stands for wifid: stores what wifid stores, with the tweak loaded into it the way a phone does it */
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <string.h>
static CFMutableDictionaryRef dict(void) { return CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks); }
static CFMutableArrayRef list(const char *s) { CFMutableArrayRef a = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks); for (; *s; s++) { int v = *s - '0'; CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &v); CFArrayAppendValue(a, n); CFRelease(n); } return a; }
static const char *show(CFDictionaryRef d) { static char b[32]; CFArrayRef a = CFDictionaryGetValue(d, CFSTR("IE_KEY_RSN_AUTHSELS")); int n = 0; for (CFIndex i = 0; i < CFArrayGetCount(a); i++) { int v; CFNumberGetValue(CFArrayGetValueAtIndex(a, i), kCFNumberIntType, &v); b[n++] = '0' + v; } b[n] = 0; return b; }
int main(int c, char **v) {
    int bad = 0, plain = c > 1; static const char *t[][4] = {{"2", "2", "2"}, {"28", "2", "2"}, {"82", "2", "2"}, {"268", "2", "2"}, {"2489", "24", "2"}, {"24", "24", "2"}, {"15", "1", "1"}, {"13", "13", "1"}, {"8", "8", "8"}, {"89", "89", "89"}, {"6", "6", "6"}, {"4", "4", "4"}, {"", "", ""}};
    for (size_t i = 0; i < sizeof t / sizeof *t; i++) for (int ft = 0; ft < 2; ft++) for (int how = 0; how < 2; how++) {
        CFMutableDictionaryRef net = dict(), e = dict(); CFMutableArrayRef a = list(t[i][0]); if (how) CFDictionaryAddValue(e, CFSTR("IE_KEY_RSN_AUTHSELS"), a); else CFDictionarySetValue(e, CFSTR("IE_KEY_RSN_AUTHSELS"), a);
        CFDictionarySetValue(net, CFSTR("RSN_IE"), e); const char *w = plain ? t[i][0] : t[i][1]; if (strcmp(show(e), w)) { printf("%s stored as %s, wanted %s\n", t[i][0], show(e), w); bad = 1; }
        CFDictionarySetValue(net, CFSTR("FT_ENABLED"), ft ? kCFBooleanTrue : kCFBooleanFalse); w = plain ? t[i][0] : t[i][ft ? 1 : 2]; const char *g = show(CFDictionaryGetValue(net, CFSTR("RSN_IE"))); if (strcmp(g, w)) { printf("%s with 802.11r %d: %s, wanted %s\n", t[i][0], ft, g, w); bad = 1; }
        if (CFDictionaryGetValue(net, CFSTR("FT_ENABLED")) != (ft ? kCFBooleanTrue : kCFBooleanFalse)) bad = 1;
        CFRelease(a); CFRelease(e); CFRelease(net);
    }
    CFMutableDictionaryRef odd = CFDictionaryCreateMutable(NULL, 0, NULL, NULL); CFDictionarySetValue(odd, (void *)7, (void *)9); CFDictionaryAddValue(odd, (void *)3, (void *)5); if (CFDictionaryGetValue(odd, (void *)7) != (void *)9) bad = 1;   /* keys that are no objects */
    CFMutableDictionaryRef d = dict(); CFDictionarySetValue(d, CFSTR("IE_KEY_RSN_AUTHSELS"), CFSTR("no list")); CFDictionarySetValue(d, CFSTR("FT_ENABLED"), kCFBooleanFalse);
    puts(bad ? "FAILED" : plain ? "without the tweak: lists as they came" : "with the tweak: all right"); return bad;
}
