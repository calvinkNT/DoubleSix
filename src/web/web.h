// web.h: what the engine needs from iOS 10, declared here so that nothing of Apple's is needed to build it
#include <objc/objc.h>
#include <objc/runtime.h>
#include <objc/message.h>
#include <stdint.h>
#include <stdio.h>
typedef double CGFloat; typedef struct { CGFloat x, y; } CGPoint; typedef struct { CGFloat width, height; } CGSize; typedef struct { CGPoint origin; CGSize size; } CGRect;
typedef long NSInteger; typedef unsigned long NSUInteger;
typedef struct CGContext *CGContextRef; typedef struct CGColorSpace *CGColorSpaceRef; typedef const void *CFTypeRef; typedef const void *CFStringRef; typedef void *CFRunLoopRef;
CGColorSpaceRef CGColorSpaceCreateDeviceRGB(void); void CGColorSpaceRelease(CGColorSpaceRef); CGContextRef CGBitmapContextCreate(void *, size_t, size_t, size_t, size_t, CGColorSpaceRef, uint32_t); void CGContextRelease(CGContextRef);
void CGContextScaleCTM(CGContextRef, CGFloat, CGFloat); void CGContextTranslateCTM(CGContextRef, CGFloat, CGFloat); void CGContextSetRGBFillColor(CGContextRef, CGFloat, CGFloat, CGFloat, CGFloat); void CGContextFillRect(CGContextRef, CGRect);
static inline CGRect rect(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { CGRect r = {{x, y}, {w, h}}; return r; }
int CFRunLoopRunInMode(CFStringRef, double, unsigned char); extern const CFStringRef kCFRunLoopDefaultMode; CFRunLoopRef CFRunLoopGetMain(void); void CFRunLoopWakeUp(CFRunLoopRef); void CFRunLoopPerformBlock(CFRunLoopRef, CFTypeRef, void (^)(void));
double CFAbsoluteTimeGetCurrent(void); void *objc_autoreleasePoolPush(void); void objc_autoreleasePoolPop(void *);
@class NSString, NSThread;
__attribute__((objc_root_class)) @interface NSObject { Class isa; }
+ (id)alloc; + (id)new; - (id)init; - (id)retain; - (oneway void)release; - (id)autorelease; - (NSString *)description; - (BOOL)respondsToSelector:(SEL)s; - (BOOL)isKindOfClass:(Class)c;
- (void)performSelector:(SEL)s onThread:(NSThread *)t withObject:(id)o waitUntilDone:(BOOL)w;
@end
@interface NSString : NSObject
+ (NSString *)stringWithUTF8String:(const char *)s; - (const char *)UTF8String; - (NSUInteger)length; - (BOOL)isEqualToString:(NSString *)s;
@end
@interface NSMutableDictionary : NSObject
- (id)objectForKey:(id)k; - (void)setObject:(id)o forKey:(id)k; - (void)removeObjectForKey:(id)k; - (void)addEntriesFromDictionary:(id)d; - (id)allKeys; - (NSUInteger)count;
@end
@interface NSArray : NSObject
- (NSUInteger)count; - (id)objectAtIndex:(NSUInteger)i;
@end
#define C(n) ((id)objc_getClass(n))
#define STR(s) [NSString stringWithUTF8String:(s)]
#define SAY(...) say(__VA_ARGS__)
void say(const char *f, ...) __attribute__((format(printf, 1, 2)));
extern const char *stage; extern char cadir[];   // what is being done: for the log when it goes wrong
void shims(void); void guards(void); void alive(void); void net_start(void);
