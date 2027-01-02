// engine.m: iOS 10's web engine (WebKit 602, from the 64-bit library cache DoubleSix installs) for a 32-bit iOS 6 app. It draws into memory; the app shows the picture.
// usage: doublesix_web SOCKET FOLDER     GPL-2.0-or-later, see LICENSE
#include <dlfcn.h>
#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/mman.h>
#include <unistd.h>
#include "ipc.h"
#include "web.h"
@interface NSObject (webkit)
+ (id)standardPreferences; - (id)evaluateWebScript:(NSString *)s; - (void)setAcceleratedCompositingEnabled:(BOOL)b; - (void)setAcceleratedDrawingEnabled:(BOOL)b; - (void)setCanvasUsesAcceleratedDrawing:(BOOL)b; - (void)setWebGLEnabled:(BOOL)b; - (void)sendScrollEvent; - (void)_updateScreenScaleFromWindow; - (void)setExposedScrollViewRect:(CGRect)r; - (void)setMediaDataLoadsAutomatically:(BOOL)b; - (void)setResourceLoadDelegate:(id)d; - (id)URL; - (NSString *)path; - (id)objectForKey:(id)k; - (void)setWebAudioEnabled:(BOOL)b; - (void)setCacheModel:(int)m; - (void)setUsesPageCache:(BOOL)b; - (void)setLocalStorageEnabled:(BOOL)b; - (void)setMinimumFontSize:(int)s; - (void)setStandardFontFamily:(NSString *)s;
- (id)initWithFrame:(CGRect)r; - (void)setContentView:(id)v; - (id)initWithFrame:(CGRect)r frameName:(NSString *)n groupName:(NSString *)g; - (void)setPreferences:(id)p; - (void)setFrameLoadDelegate:(id)d; - (void)setUIDelegate:(id)d; - (void)setPolicyDelegate:(id)d; - (void)setCustomUserAgent:(NSString *)s; - (void)setFrame:(CGRect)r;
- (id)mainFrame; - (void)loadRequest:(id)q; - (void)loadHTMLString:(NSString *)s baseURL:(id)u; - (NSString *)stringByEvaluatingJavaScriptFromString:(NSString *)s; - (BOOL)goBack; - (BOOL)goForward; - (BOOL)canGoBack; - (BOOL)canGoForward; - (void)reload:(id)s; - (void)stopLoading:(id)s; - (NSString *)mainFrameURL; - (NSString *)mainFrameTitle;
- (void)displayRectIgnoringOpacity:(CGRect)r inContext:(CGContextRef)c; - (void)layoutIfNeeded; + (id)URLWithString:(NSString *)s; + (id)requestWithURL:(id)u; - (NSInteger)code; - (NSString *)localizedDescription; - (void)use; - (id)userInfo;
- (id)initWithMouseEventType:(int)t timeStamp:(double)s location:(CGPoint)p; - (void)sendEventSynchronously:(id)e; - (void)makeKeyWindow; - (id)frameView; - (id)documentView; - (id)superview; - (void)scrollPoint:(CGPoint)p; - (void)scrollPoint:(CGPoint)p; - (CGRect)documentVisibleRect; - (CGRect)frame; - (CGRect)bounds; - (void)setDelegate:(id)d; + (void)emptyInMemoryResources; - (void)setScreenScale:(CGFloat)s; - (void)setActive:(BOOL)a; - (void)setVisible:(BOOL)v;
@end
char cadir[1024]; static int sock; static id win, view, delegate; static uint8_t *fb; static int vw = 320, vh = 416, px = 2, sx, sy, dirty, busy, loading, redraws; static volatile int paused; static double lastpage; static char home[];
static int wr(const void *p, size_t n) { const char *b = p; while (n) { ssize_t k = write(sock, b, n); if (k <= 0) { say("the app is gone"); _exit(0); } b += k; n -= k; } return 0; }
static int rd(void *p, size_t n) { char *b = p; while (n) { ssize_t k = read(sock, b, n); if (k <= 0) return -1; b += k; n -= k; } return 0; }
static void post(int t, int a, int b, int c, int d, const char *s) { static pthread_mutex_t k = PTHREAD_MUTEX_INITIALIZER; Msg m = {MAGIC, t, a, b, c, d, s ? (uint32_t)strlen(s) : 0}; pthread_mutex_lock(&k); wr(&m, sizeof m); if (m.len) wr(s, m.len); pthread_mutex_unlock(&k); }
static int num(const char *js) { const char *s = [[view stringByEvaluatingJavaScriptFromString:STR(js)] UTF8String]; return s ? atoi(s) : 0; }
static void page(void) {
    static char was[8192]; char b[8192], k[8292]; static char wk[8292]; stage = "asking for the page's size"; int w = num("document.documentElement?Math.max(document.documentElement.scrollWidth,document.body?document.body.scrollWidth:0):0"), h = num("document.documentElement?Math.max(document.documentElement.scrollHeight,document.body?document.body.scrollHeight:0):0");
    const char *u = [[view mainFrameURL] UTF8String], *t = [[view mainFrameTitle] UTF8String]; snprintf(b, sizeof b, "%.6000s\n%.1000s", u ? u : "", t ? t : ""); int f = !!loading | !![view canGoBack] << 1 | !![view canGoForward] << 2;
    snprintf(k, sizeof k, "%d %d %d %s", w, h, f, b); if (strcmp(k, wk)) { strcpy(wk, k); strcpy(was, b); post(M_PAGE, w, h, f, 0, b); } lastpage = CFAbsoluteTimeGetCurrent();
}
static void draw(void) {
    stage = "laying out and drawing"; double t = CFAbsoluteTimeGetCurrent(); int W = vw * px, H = vh * px; dirty = 0; busy = 1;
    CGColorSpaceRef s = CGColorSpaceCreateDeviceRGB(); CGContextRef c = CGBitmapContextCreate(fb, W, H, 8, W * 4, s, 2 | 2 << 12); CGColorSpaceRelease(s); if (!c) { say("no picture of %d x %d", W, H); return; }
    CGContextSetRGBFillColor(c, 1, 1, 1, 1); CGContextFillRect(c, rect(0, 0, W, H)); CGContextTranslateCTM(c, 0, H); CGContextScaleCTM(c, px, -px);
    [view displayRectIgnoringOpacity:rect(0, 0, vw, vh) inContext:c]; CGContextRelease(c); dirty = 0;
    if (redraws++ < 5 || CFAbsoluteTimeGetCurrent() - t > 0.5) say("picture %d: %.0f ms", redraws, (CFAbsoluteTimeGetCurrent() - t) * 1000);
    post(M_PICTURE, W, H, sx, sy, 0);
}
static void setdirty(id s, SEL c) { dirty = 1; }
static void setdirtyr(id s, SEL c, CGRect r) { dirty = 1; }
static id scroller(void) { id v = [[[view mainFrame] frameView] documentView]; while (v && ![v isKindOfClass:objc_getClass("WAKScrollView")]) v = [v superview]; return v; }
// to a place on the page. Not setActualScrollPosition:, which counts from where the page already is.
static int own; static void scrollto(double x, double y) { CGPoint p = {x > 0 ? x : 0, y > 0 ? y : 0}; own++; [scroller() scrollPoint:p]; [[view mainFrame] sendScrollEvent]; own--; CGRect r = [scroller() documentVisibleRect]; sx = r.origin.x; sy = r.origin.y; dirty = 1; }
// What sites expect and iOS 10 does not have yet, in every page before its own scripts. Above all IntersectionObserver: sites use it to show things and load pictures when they are scrolled to.
static const char newer[] = "(function(W){'use strict';function d(o,n,f){if(o&&!(n in o))Object.defineProperty(o,n,{value:f,writable:true,configurable:true})}"
    "if(W.HTMLMediaElement){HTMLMediaElement.prototype.canPlayType=function(){return''};HTMLMediaElement.prototype.play=function(){return Promise.reject(Object.assign(new Error('no video here'),{name:'NotSupportedError'}))}}"
    "d(W,'globalThis',W);d(Object,'entries',function(o){return Object.keys(o).map(function(k){return[k,o[k]]})});d(Object,'values',function(o){return Object.keys(o).map(function(k){return o[k]})});"
    "d(Object,'fromEntries',function(i){var o={};Array.from(i).forEach(function(e){o[e[0]]=e[1]});return o});d(W,'queueMicrotask',function(f){Promise.resolve().then(f)});"
    "d(Array.prototype,'flat',function(n){n=n===undefined?1:n;return n<1?this.slice():this.reduce(function(a,x){return a.concat(Array.isArray(x)?x.flat(n-1):[x])},[])});d(Array.prototype,'flatMap',function(f,t){return this.map(f,t).flat()});"
    "d(Array.prototype,'at',function(i){return this[i<0?this.length+i:i]});d(String.prototype,'replaceAll',function(a,b){return a instanceof RegExp?this.replace(a,b):this.split(a).join(typeof b=='function'?b(a):b)});"
    "d(String.prototype,'padStart',function(n,c){var s=String(this);c=c===undefined?' ':String(c);return s.length>=n||!c?s:c.repeat(Math.ceil((n-s.length)/c.length)).slice(0,n-s.length)+s});"
    "d(Promise.prototype,'finally',function(f){return this.then(function(v){return Promise.resolve(f()).then(function(){return v})},function(e){return Promise.resolve(f()).then(function(){throw e})})});"
    "d(Promise,'allSettled',function(l){return Promise.all(Array.from(l).map(function(p){return Promise.resolve(p).then(function(v){return{status:'fulfilled',value:v}},function(e){return{status:'rejected',reason:e}})}))});"
    "d(W,'requestIdleCallback',function(f){return setTimeout(function(){f({didTimeout:false,timeRemaining:function(){return 10}})},30)});d(W,'cancelIdleCallback',function(i){clearTimeout(i)});"
    "var all=[],timer=0;function R(l,t,r,b){return{left:l,top:t,right:r,bottom:b,x:l,y:t,width:Math.max(0,r-l),height:Math.max(0,b-t)}}"
    "function look(){all.slice().forEach(function(o){var q=[],w=W.innerWidth,h=W.innerHeight,m=o.m,v=R(-m[3](w),-m[0](h),w+m[1](w),h+m[2](h));if(o.r&&o.r.getBoundingClientRect){var z=o.r.getBoundingClientRect();v=R(z.left-m[3](z.width),z.top-m[0](z.height),z.right+m[1](z.width),z.bottom+m[2](z.height))}"
    "o.t.forEach(function(e){var b=e.n.getBoundingClientRect(),i=R(Math.max(b.left,v.left),Math.max(b.top,v.top),Math.min(b.right,v.right),Math.min(b.bottom,v.bottom)),on=document.documentElement.contains(e.n)&&i.right>=i.left&&i.bottom>=i.top&&!!(b.width||b.height||e.n.getClientRects().length),"
    "a=b.width*b.height,p=on?(a?Math.min(1,i.width*i.height/a):1):0,s=on?o.thresholds.filter(function(x){return x<=p}).length+1:0;if(s!==e.s){e.s=s;q.push({target:e.n,isIntersecting:on&&p>=o.thresholds[0],intersectionRatio:p,boundingClientRect:b,intersectionRect:on?i:R(0,0,0,0),rootBounds:v,time:performance.now()})}});"
    "if(q.length)try{o.f.call(o,q,o)}catch(x){setTimeout(function(){throw x})}})}"
    "function soon(){if(!timer)timer=setTimeout(function(){timer=0;look();if(all.length)timer=setTimeout(function(){timer=0;soon()},400)},60)}"
    "function I(f,o){o=o||{};var t=o.threshold===undefined?[0]:[].concat(o.threshold),g=String(o.rootMargin||'0px').trim().split(/\\s+/);g=[g[0],g[1]||g[0],g[2]||g[0],g[3]||g[1]||g[0]];this.f=f;this.r=this.root=o.root||null;this.thresholds=t.length?t.sort(function(a,b){return a-b}):[0];this.rootMargin=g.join(' ');"
    "this.m=g.map(function(x){var n=parseFloat(x)||0,p=/%$/.test(x);return function(z){return p?z*n/100:n}});this.t=[]}"
    "I.prototype={constructor:I,observe:function(n){if(this.t.some(function(e){return e.n===n}))return;this.t.push({n:n,s:-1});if(all.indexOf(this)<0)all.push(this);soon()},unobserve:function(n){this.t=this.t.filter(function(e){return e.n!==n});if(!this.t.length)this.disconnect()},"
    "disconnect:function(){this.t=[];all=all.filter(function(o){return o!==this},this)},takeRecords:function(){return[]}};d(W,'IntersectionObserver',I);function E(){}E.prototype={get isIntersecting(){return false},get intersectionRatio(){return 0}};d(W,'IntersectionObserverEntry',E);W.addEventListener('scroll',soon,true);W.addEventListener('resize',soon);"
    // Scripts of the type "module" are too new for this engine and do not run. Where a page has no others, its pictures for browsers without scripts are shown when they come near.
    "document.addEventListener('DOMContentLoaded',function(){var D=document;if(!D.querySelector('script[type=module]')||D.querySelector('script[nomodule]'))return;"
    "[].forEach.call(D.querySelectorAll('noscript'),function(n){if(!/<img/i.test(n.textContent)||!n.parentElement)return;var o=new IntersectionObserver(function(l){if(!l[l.length-1].isIntersecting)return;o.disconnect();var t=D.createElement('div'),p=n.previousElementSibling,i=p&&(p.tagName=='IMG'?p:p.querySelector('img'));"
    "if(i&&i.naturalWidth>1&&!/^data:/.test(i.currentSrc||i.src))return;t.innerHTML=n.textContent;if(!t.querySelector('img'))return;if(i)p.style.display='none';while(t.firstChild)n.parentElement.insertBefore(t.firstChild,n)},{rootMargin:'600px'});o.observe(n.parentElement)})})"
    "})(window)";
@interface DSDelegate : NSObject
@end
static void failed(id e) { NSInteger c = [e code]; loading = 0; dirty = 1; const char *d = [[e localizedDescription] UTF8String]; say("page: failed: %ld %s", (long)c, d ? d : "?"); if (c != -999 && c != 102) { char b[700]; snprintf(b, sizeof b, "The page could not be opened.\n%.600s", d ? d : ""); post(M_SAY, 0, 0, 0, 0, b); } }
@implementation DSDelegate
// A page that scrolls itself asks here, by how far: iOS leaves the scrolling to the app around the page.
- (BOOL)scrollView:(id)v shouldScrollToPoint:(CGPoint)p { if (own || v != scroller()) return 1; CGPoint o = [v documentVisibleRect].origin; o.x += p.x; o.y += p.y; scrollto(o.x, o.y); post(M_SCROLLED, sx, sy, 0, 0, 0); return 0; }
- (void)webView:(id)w didStartProvisionalLoadForFrame:(id)f { if (f == [w mainFrame]) { loading = 1; lastpage = 0; } }
- (void)webView:(id)w didCommitLoadForFrame:(id)f { if (f == [w mainFrame]) { say("page: %s", [[w mainFrameURL] UTF8String]); [scroller() setDelegate:delegate]; sx = sy = 0; dirty = 1; lastpage = 0; } }
// Videos and sounds cannot play (see shims.m): refused here, so the page is told at once and does not wait.
- (id)webView:(id)w resource:(id)i willSendRequest:(id)q redirectResponse:(id)r fromDataSource:(id)d {
    const char *u = [[[q URL] path] UTF8String], *e = u ? strrchr(u, '.') : 0; static const char *const no[] = {"mp4", "m4v", "mov", "webm", "m3u8", "mp3", "m4a", "aac", "ogg", "ogv", "wav", "ts", "mpd"}; if (!e || strchr(e, '/')) return q;
    for (int k = 0; k < 13; k++) if (!strcasecmp(e + 1, no[k])) return 0;
    return q;
}
- (void)webView:(id)w didClearWindowObject:(id)o forFrame:(id)f { [o evaluateWebScript:STR(newer)]; }
- (void)webView:(id)w didFinishLoadForFrame:(id)f { if (f == [w mainFrame]) { say("page: finished"); loading = 0; dirty = 1; lastpage = 0; } }
- (void)webView:(id)w didFailLoadWithError:(id)e forFrame:(id)f { if (f == [w mainFrame]) failed(e); }
- (void)webView:(id)w didFailProvisionalLoadWithError:(id)e forFrame:(id)f { if (f == [w mainFrame]) failed(e); }
- (void)webView:(id)w runJavaScriptAlertPanelWithMessage:(NSString *)m initiatedByFrame:(id)f { const char *s = [m UTF8String]; post(M_SAY, 0, 0, 0, 0, s ? s : ""); }
- (id)webView:(id)w createWebViewWithRequest:(id)q { if (q) [[w mainFrame] loadRequest:q]; return 0; }   // no second window: it opens here
- (void)webView:(id)w decidePolicyForNewWindowAction:(id)a request:(id)q newFrameName:(NSString *)n decisionListener:(id)l { [[w mainFrame] loadRequest:q]; [l performSelector:sel_registerName("ignore")]; }
@end
@interface NSObject (sel0)
- (id)performSelector:(SEL)s;
@end
static void mouse(int t, int x, int y) { CGPoint p = {x, y}; id e = [[C("WebEvent") alloc] initWithMouseEventType:t timeStamp:CFAbsoluteTimeGetCurrent() location:p]; [win sendEventSynchronously:e]; [e release]; }
static void handle(Msg *m, char *s) {
    switch (m->type) {
        case M_SIZE: if (m->a < 50 || m->b < 50 || m->a > 1100 || m->b > 1100 || m->c < 1 || m->c > 3) break; vw = m->a; vh = m->b; px = m->c; [view setFrame:rect(0, 0, vw, vh)]; [win setExposedScrollViewRect:rect(0, 0, vw, vh)]; dirty = 1; break;
        case M_LOAD: stage = "starting to load a page"; say("asked for %s", s); if (!strcmp(s, "about:home")) [[view mainFrame] loadHTMLString:STR(home) baseURL:[C("NSURL") URLWithString:@"about:home"]]; else { id u = [C("NSURL") URLWithString:STR(s)]; if (u) [[view mainFrame] loadRequest:[C("NSURLRequest") requestWithURL:u]]; else post(M_SAY, 0, 0, 0, 0, "This is not an address."); } break;
#ifdef TEST
        case 99: { const char *r = [[view stringByEvaluatingJavaScriptFromString:STR(s)] UTF8String]; say("js: %.1900s", r ? r : "?"); break; }
#endif
        case M_BACK: [view goBack]; break;
        case M_FORWARD: [view goForward]; break;
        case M_RELOAD: [view reload:0]; break;
        case M_STOP: [view stopLoading:0]; loading = 0; lastpage = 0; break;
        case M_SCROLL: { stage = "scrolling"; if (sx == m->a && sy == m->b) break; scrollto(m->a, m->b); break; }
        case M_TAP: stage = "a tap"; mouse(2, m->a, m->b); mouse(0, m->a, m->b); mouse(1, m->a, m->b); dirty = 1; lastpage = 0; break;
        case M_SHOWN: busy = 0; break;
        case M_MEMORY: stage = "freeing memory"; say("memory is low"); [C("WebCache") emptyInMemoryResources]; [C("WebView") performSelector:sel_registerName("_handleMemoryWarning")]; break;
    }
}
static void *reader(void *x) {
    for (;;) {
        Msg m; if (rd(&m, sizeof m) || m.magic != MAGIC || m.len > MAXTEXT) { say("the app has closed"); _exit(0); }
        char *s = calloc(m.len + 1, 1); if (m.len && rd(s, m.len)) _exit(0);
        if (m.type == M_PAUSE) { paused = m.a; free(s); continue; }
        CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopDefaultMode, ^{ Msg n = m; handle(&n, s); free(s); }); CFRunLoopWakeUp(CFRunLoopGetMain());
    }
    return 0;
}
static void hook(const char *c, const char *s, IMP f) { Class k = objc_getClass(c); Method m = class_getInstanceMethod(k, sel_registerName(s)); if (m) class_replaceMethod(k, sel_registerName(s), f, method_getTypeEncoding(m)); else say("nothing to replace: %s %s", c, s); }
int main(int argc, char **argv) {
    guards(); objc_autoreleasePoolPush(); if (argc < 3) return 2;
    sock = atoi(argv[1]); snprintf(cadir, sizeof cadir, "%s", argv[2]); say("DoubleSix Web 1.1 beta 2");
    int f = open(FB_PATH, O_RDWR | O_CREAT, 0600); size_t z = 16 << 20; if (f < 0 || ftruncate(f, z) || (fb = mmap(0, z, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0)) == MAP_FAILED) { say("no memory for the picture"); return 3; } close(f);
    setenv("JSC_useJIT", "0", 1); setenv("JSC_useRegExpJIT", "0", 1);   // no machine code made while running: that needs a right this program does not have
    void *icu = dlopen("/usr/lib/libicucore.A.dylib", RTLD_NOW); void (*where)(const char *) = icu ? dlsym(icu, "u_setDataDirectory") : 0; if (where) where(cadir); else say("no u_setDataDirectory");   // text data of its own version: iOS 6 has an older one
    stage = "loading iOS 10's WebKit"; if (!dlopen("/System/Library/PrivateFrameworks/WebKitLegacy.framework/WebKitLegacy", RTLD_NOW)) { say("WebKit: %s", dlerror()); return 4; } alive(); say("WebKit is loaded");
    shims(); const char *in[] = {"_ZN3JSC19initializeThreadingEv", "_ZN3WTF20initializeMainThreadEv", "_ZN3WTF7RunLoop21initializeMainRunLoopEv"};
    stage = "starting JavaScript"; for (int i = 0; i < 3; i++) { void (*g)(void) = dlsym(RTLD_DEFAULT, in[i]); if (!g) { say("no %s", in[i]); return 5; } g(); } alive();
    stage = "starting the network"; net_start(); alive();
    stage = "making the web view"; id p = [C("WebPreferences") standardPreferences];
    [p setAcceleratedCompositingEnabled:0]; [p setAcceleratedDrawingEnabled:0]; [p setCanvasUsesAcceleratedDrawing:0]; [p setWebGLEnabled:0]; [p setWebAudioEnabled:0]; [p setMediaDataLoadsAutomatically:0]; [p setUsesPageCache:0]; [p setCacheModel:0];
    hook("WAKWindow", "setNeedsDisplay", (IMP)setdirty); hook("WAKWindow", "setNeedsDisplayInRect:", (IMP)setdirtyr);
    win = [[C("WAKWindow") alloc] initWithFrame:rect(0, 0, vw, vh)]; view = [[C("WebView") alloc] initWithFrame:rect(0, 0, vw, vh) frameName:@"" groupName:@""]; [win setScreenScale:px]; [win setContentView:view]; [win setExposedScrollViewRect:rect(0, 0, vw, vh)]; [view setPreferences:p]; [view _updateScreenScaleFromWindow];   // the last one: innerWidth and innerHeight, else 0
   
    id d = delegate = [DSDelegate new]; [view setFrameLoadDelegate:d]; [view setUIDelegate:d]; [view setResourceLoadDelegate:d]; [view setPolicyDelegate:d]; [win makeKeyWindow];
    [view setCustomUserAgent:@"Mozilla/5.0 (iPhone; CPU iPhone OS 10_2_1 like Mac OS X) AppleWebKit/602.4.6 (KHTML, like Gecko) Version/10.0 Mobile/14D27 Safari/602.1"];   // what this engine is
    say("the web view is ready"); post(M_READY, 0, 0, 0, 0, 0); pthread_t t; pthread_create(&t, 0, reader, 0);
    for (;;) {
        while (paused) { alive(); usleep(200000); }   // the app is in the background: no work, no battery
        void *pool = objc_autoreleasePoolPush(); alive(); stage = "running the page"; CFRunLoopRunInMode(kCFRunLoopDefaultMode, dirty && !busy ? 0.005 : 0.1, 1);
        double n = CFAbsoluteTimeGetCurrent(); if (n - lastpage > (loading ? 0.5 : 2)) page();
        static double drawn; if (dirty && !busy && n - drawn > 0.03) { draw(); drawn = CFAbsoluteTimeGetCurrent(); }
        objc_autoreleasePoolPop(pool);
    }
}
static char home[] = "<!doctype html><meta name=viewport content='width=device-width'><title>DoubleSix Web</title><style>body{font:16px Helvetica;margin:20px;color:#222}h1{font-size:24px}.b{display:flex;margin:14px 0}.b div{flex:1;height:44px;border-radius:8px;margin-right:8px;background:linear-gradient(#5ac8fa,#007aff)}.b div:nth-child(2){background:linear-gradient(#ffcc00,#ff9500)}.b div:nth-child(3){background:linear-gradient(#a8e063,#4cd964)}a{color:#007aff;display:block;padding:12px 0;border-top:1px solid #ddd}li{margin:4px 0}</style>"
"<h1>It works</h1><p>This page is drawn by iOS 10's web engine.</p><p style='background:#fff3cd;border-radius:8px;padding:10px;font-size:14px'><b>1.1 beta 2: a pre-release for testing.</b> Expect crashes and sites that look wrong. Do not use it for anything important.</p><div class=b><div></div><div></div><div></div></div><ul id=l></ul><a href='https://example.com/'>example.com</a><a href='https://en.m.wikipedia.org/wiki/IPhone_6'>Wikipedia: iPhone 6</a><a href='https://html5test.co/'>html5test.co</a><a href='https://www.howsmyssl.com/a/check'>howsmyssl.com (is TLS modern?)</a>"
"<script>var t=[['Arrow functions',()=>[1,2].map(x=>x*2)[1]==4],['Promise',()=>!!Promise.resolve],['Flexbox',()=>CSS.supports('display','flex')],['CSS variables',()=>CSS.supports('color','var(--a)')],['fetch()',()=>!!window.fetch],['CSS grid',()=>CSS.supports('display','grid')],['async functions',()=>{try{new Function('async()=>1');return 1}catch(e){return 0}}]];l.innerHTML=t.map(x=>'<li>'+x[0]+': '+(x[1]()?'yes':'no')).join('')</script>";
