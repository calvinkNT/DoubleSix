// shims.m: iOS 10's web engine asks services that iOS 6 does not have (cfprefsd, lsd, the network agents). Here are the answers, inside this process only.
#include <dlfcn.h>
#include <pthread.h>
#include "web.h"
static void put(const char *c, const char *s, IMP f, BOOL meta) {
    Class k = objc_getClass(c); if (k && meta) k = object_getClass(k); Method m = k ? class_getInstanceMethod(k, sel_registerName(s)) : 0;
    if (!m) { SAY("nothing to replace: %s %s", c, s); return; }
    class_replaceMethod(k, sel_registerName(s), f, method_getTypeEncoding(m));
}
// ---- settings: kept in memory
static NSMutableDictionary *set, *reg; static pthread_mutex_t lk = PTHREAD_MUTEX_INITIALIZER;
static id get(id k) { if (!k) return 0; pthread_mutex_lock(&lk); id v = [set objectForKey:k]; if (!v) v = [reg objectForKey:k]; [v retain]; pthread_mutex_unlock(&lk); return v; }
static void store(id v, id k) { if (!k) return; pthread_mutex_lock(&lk); if (v) [set setObject:v forKey:k]; else [set removeObjectForKey:k]; pthread_mutex_unlock(&lk); }
static id p_app(id s, SEL c, id k, id i, id n, id u) { return get(k); }
static id p_val(id s, SEL c, id k, id i, id u, id h, id n) { return 0; }
static void p_set(id s, SEL c, id v, id k, id i, id n, id u) { store(v, k); }
static void p_reg(id s, SEL c, id d) { pthread_mutex_lock(&lk); [reg addEntriesFromDictionary:d]; pthread_mutex_unlock(&lk); }
static id p_dict(id s, SEL c, id a, id n) { pthread_mutex_lock(&lk); NSMutableDictionary *d = [NSMutableDictionary new]; [d addEntriesFromDictionary:reg]; [d addEntriesFromDictionary:set]; pthread_mutex_unlock(&lk); return d; }
@interface NSObject (langs)
+ (id)arrayWithObject:(id)o;
@end
static id langs(id s, SEL c) { return [(id)objc_getClass("NSArray") arrayWithObject:[(id)objc_getClass("NSString") performSelector:sel_registerName("stringWithUTF8String:") withObject:(id)"en"]]; }
static BOOL no(id s, SEL c) { return 0; }
static BOOL yes(id s, SEL c) { return 1; }
static id nil_(id s, SEL c) { return 0; }
static void nothing(id s, SEL c) {}
static id none(id s, SEL c) { return [(id)objc_getClass("NSArray") performSelector:sel_registerName("array")]; }
static id itself(id s, SEL c) { return s; }
void shims(void) {
    set = [NSMutableDictionary new]; reg = [NSMutableDictionary new];
#define P(s, f) put("_CFXPreferences", s, (IMP)f, 0)
    P("copyAppValueForKey:identifier:container:configurationURL:", p_app); P("setValue:forKey:appIdentifier:container:configurationURL:", p_set); P("registerDefaultValues:", p_reg); P("copyDictionaryForApp:withContainer:", p_dict);
    P("copyValueForKey:identifier:user:host:container:", p_val); P("setValue:forKey:identifier:user:host:container:", nothing); P("copyValuesForKeys:identifier:user:host:container:", nil_); P("copyKeyListForIdentifier:user:host:container:", nil_);
    P("copyDictionaryForSourceWithIdentifier:", nil_); P("setValuesForKeys:removingValuesForKeys:identifier:user:host:container:", nothing);
    P("appSynchronizeWithIdentifier:container:", yes); P("synchronizeIdentifier:user:host:container:", yes); P("appValueIsForcedForKey:appIdentifier:", nil_); P("hasNonRegisteredValueForKey:appIdentifier:container:configurationURL:", nil_);
    P("registerUserDefaultsInstance:configurationURL:", nothing); P("unregisterUserDefaultsInstance:", nothing); P("addSuitePreferences:toAppIdentifier:container:", nothing);
    put("_LSQueryContext", "resolveQueries:cachingStrategy:error:", (IMP)nil_, 0);   // file types and apps
    put("CPNetworkObserver", "addNetworkReachableObserver:selector:", (IMP)nothing, 0); put("CPNetworkObserver", "isNetworkReachable", (IMP)yes, 0);
    dlopen("/System/Library/Frameworks/NetworkExtension.framework/NetworkExtension", RTLD_NOW); put("NEFilterSource", "filterRequired", (IMP)no, 1);   // no content filter
    dlopen("/System/Library/PrivateFrameworks/WebContentAnalysis.framework/WebContentAnalysis", RTLD_NOW); put("WebFilterEvaluator", "isManagedSession", (IMP)no, 1);
    put("NSLocale", "systemLanguages", (IMP)langs, 1);   // its list is not in iOS 6
    // Videos and sounds: iOS 10's ask the media service, which iOS 6 does not have, and wait 6 s for it each time. There is no playing then; a video shows its still picture.
    dlopen("/System/Library/PrivateFrameworks/Celestial.framework/Celestial", RTLD_NOW); put("AVSystemController", "sharedAVSystemController", (IMP)nil_, 1);
    put("WebMediaSessionHelper", "initWithCallback:", (IMP)itself, 0); put("WebMediaSessionHelper", "allocateVolumeView", (IMP)nothing, 0); put("WebMediaSessionHelper", "hasWirelessTargetsAvailable", (IMP)no, 0);
    put("WebMediaSessionHelper", "startMonitoringAirPlayRoutes", (IMP)nothing, 0); put("WebMediaSessionHelper", "stopMonitoringAirPlayRoutes", (IMP)nothing, 0);
    dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_NOW); put("AVURLAsset", "audiovisualMIMETypes", (IMP)none, 1); put("AVURLAsset", "audiovisualTypes", (IMP)none, 1); put("AVURLAsset", "initWithURL:options:", (IMP)nil_, 0);
}
