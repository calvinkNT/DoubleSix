// app.m: DoubleSix Web, a small 32-bit iOS 6 app. It starts the 64-bit web engine (engine.m), shows its picture and sends it what the user does.
// GPL-2.0-or-later, see LICENSE
#define OS_OBJECT_USE_OBJC 0
#include <dispatch/dispatch.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#include <objc/runtime.h>
#include "ipc.h"
typedef float CGFloat; typedef struct { CGFloat x, y; } CGPoint; typedef struct { CGFloat width, height; } CGSize; typedef struct { CGPoint origin; CGSize size; } CGRect; typedef int NSInteger; typedef unsigned NSUInteger; typedef struct { NSUInteger location, length; } NSRange;
static CGRect rect(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { CGRect r = {{x, y}, {w, h}}; return r; }
typedef void *Ref; Ref CGColorSpaceCreateDeviceRGB(void); void CGColorSpaceRelease(Ref); Ref CGDataProviderCreateWithData(void *, const void *, size_t, void (*)(void *, const void *, size_t)); void CGDataProviderRelease(Ref); void CGImageRelease(Ref);
Ref CGImageCreate(size_t, size_t, size_t, size_t, size_t, Ref, uint32_t, Ref, const CGFloat *, bool, int);
Ref CFURLCreateStringByAddingPercentEscapes(Ref, id, id, id, uint32_t); int UIApplicationMain(int, char **, id, id);
@class NSString;
__attribute__((objc_root_class)) @interface NSObject { Class isa; }
+ (id)alloc; + (id)new; - (id)init; - (id)retain; - (oneway void)release; - (id)autorelease;
@end
@interface NSObject (all)
+ (NSString *)stringWithUTF8String:(const char *)s; + (NSString *)stringWithFormat:(NSString *)f, ...; - (const char *)UTF8String; - (NSUInteger)length; + (id)mainBundle; - (NSString *)resourcePath; + (id)sharedApplication; + (id)mainScreen; - (CGRect)bounds; - (CGRect)applicationFrame; - (CGFloat)scale; + (id)currentDevice; - (NSString *)systemVersion;
- (id)initWithFrame:(CGRect)r; - (void)setFrame:(CGRect)r; - (CGRect)frame; - (void)addSubview:(id)v; - (void)removeFromSuperview; - (void)setRootViewController:(id)c; - (id)view; - (void)makeKeyAndVisible; - (void)setBackgroundColor:(id)c; + (id)whiteColor; + (id)scrollViewTexturedBackgroundColor; - (void)setDelegate:(id)d; - (void)setHidden:(BOOL)h;
- (void)setContentSize:(CGSize)s; - (CGPoint)contentOffset; - (void)setContentOffset:(CGPoint)p; - (void)setContentOffset:(CGPoint)p animated:(BOOL)a; - (BOOL)isTracking; - (BOOL)isDecelerating; - (void)setAlwaysBounceVertical:(BOOL)b; - (void)setScrollsToTop:(BOOL)b;
- (void)setImage:(id)i; + (id)imageWithCGImage:(Ref)i scale:(CGFloat)s orientation:(NSInteger)o; - (id)initWithTarget:(id)t action:(SEL)s; - (void)addGestureRecognizer:(id)g; - (CGPoint)locationInView:(id)v;
- (void)setText:(NSString *)t; - (NSString *)text; - (void)setPlaceholder:(NSString *)t; - (void)setBorderStyle:(NSInteger)s; - (void)setKeyboardType:(NSInteger)s; - (void)setReturnKeyType:(NSInteger)s; - (void)setAutocapitalizationType:(NSInteger)s; - (void)setAutocorrectionType:(NSInteger)s; - (void)setClearButtonMode:(NSInteger)s; - (void)setContentVerticalAlignment:(NSInteger)s; - (void)setFont:(id)f; + (id)systemFontOfSize:(CGFloat)s; + (id)fontWithName:(NSString *)n size:(CGFloat)s; - (BOOL)resignFirstResponder; - (BOOL)isFirstResponder; - (void)setEditable:(BOOL)e; - (void)setAdjustsFontSizeToFitWidth:(BOOL)b; - (void)selectAll:(id)s;
- (id)initWithBarButtonSystemItem:(NSInteger)i target:(id)t action:(SEL)s; - (id)initWithTitle:(NSString *)n style:(NSInteger)i target:(id)t action:(SEL)s; - (void)setItems:(id)a; - (void)setEnabled:(BOOL)e; + (id)arrayWithObjects:(id)o, ...; - (void)setNetworkActivityIndicatorVisible:(BOOL)b;
- (id)initWithTitle:(NSString *)t message:(NSString *)m delegate:(id)d cancelButtonTitle:(NSString *)c otherButtonTitles:(NSString *)o, ...; - (void)show; + (id)generalPasteboard; - (void)setString:(NSString *)s; - (void)scrollRangeToVisible:(NSRange)r;
@end
#define C(n) ((id)objc_getClass(n))
#define STR(s) [C("NSString") stringWithUTF8String:(s)]
static int sock = -1, lg = -1; static pid_t pid; static uint8_t *fb; static id win, bar, tools, field, page, picture, backb, fwdb, stopb, logv; static int W, H, px, posx, posy, pw, ph, flags, waiting, moving, sentx, senty, tries, paused; static char dir[1024], url[6100], want[6100] = "about:home";
static void note(const char *f, ...) { char b[700]; int n = snprintf(b, sizeof b, "app: "); va_list a; va_start(a, f); n += vsnprintf(b + n, sizeof b - n - 1, f, a); va_end(a); if (n > (int)sizeof b - 2) n = sizeof b - 2; b[n++] = '\n'; if (lg >= 0) write(lg, b, n); }
static void post(int t, int a, int b, int c, const char *s) {
    if (sock < 0) return;
    Msg m = {MAGIC, t, a, b, c, 0, s ? (uint32_t)strlen(s) : 0}; char *p = malloc(sizeof m + m.len); memcpy(p, &m, sizeof m); if (s) memcpy(p + sizeof m, s, m.len); size_t n = sizeof m + m.len, o = 0;
    while (o < n) { ssize_t k = write(sock, p + o, n - o); if (k < 0 && errno == EINTR) continue; if (k <= 0) break; o += k; } free(p);
}
static void alert(const char *t, const char *m) { id a = [[C("UIAlertView") alloc] initWithTitle:STR(t) message:STR(m) delegate:0 cancelButtonTitle:@"OK" otherButtonTitles:0]; [a show]; [a release]; }
static void freepic(void *i, const void *p, size_t n) { free((void *)p); }
static void scrolled(void) {
    if (waiting || paused) return; CGPoint o = [page contentOffset]; int x = o.x, y = o.y; if (x > pw - W) x = pw - W; if (y > ph - H) y = ph - H; if (x < 0) x = 0; if (y < 0) y = 0;
    if (x != sentx || y != senty) { sentx = x; senty = y; waiting = 1; post(M_SCROLL, x, y, 0, 0); }
}
static void size(void) { CGSize s = {pw > W ? pw : W, ph > H ? ph : H}; [page setContentSize:s]; }
static void got(Msg m, char *s) {
    switch (m.type) {
        case M_READY: tries = 0; note("the engine is ready"); post(M_SIZE, W, H, px, 0); post(M_LOAD, 0, 0, 0, want); break;
        case M_PICTURE: {
            size_t n = (size_t)m.a * m.b * 4; if (!n || n > 16u << 20) break; uint8_t *p = malloc(n); if (!p) break; memcpy(p, fb, n); post(M_SHOWN, 0, 0, 0, 0);
            Ref c = CGColorSpaceCreateDeviceRGB(), d = CGDataProviderCreateWithData(0, p, n, freepic), i = CGImageCreate(m.a, m.b, 8, 32, m.a * 4, c, 6 | 2 << 12, d, 0, 0, 0); CGDataProviderRelease(d); CGColorSpaceRelease(c);
            [picture setImage:[C("UIImage") imageWithCGImage:i scale:px orientation:0]]; CGImageRelease(i); posx = m.c; posy = m.d; [picture setFrame:rect(posx, posy, (float)m.a / px, (float)m.b / px)]; waiting = 0; scrolled(); break; }
        case M_PAGE: {
            char *t = strchr(s, '\n'); if (t) *t++ = 0; pw = m.a; ph = m.b; flags = m.c; if (!strcmp(s, "")) snprintf(url, sizeof url, "%s", want); else if (strcmp(s, url)) { snprintf(url, sizeof url, "%s", s); snprintf(want, sizeof want, "%s", s); }
            size(); if (![field isFirstResponder]) [field setText:strcmp(url, "about:home") ? STR(url) : @""]; [backb setEnabled:!!(flags & 2)]; [fwdb setEnabled:!!(flags & 4)]; [stopb setEnabled:flags & 1]; [[C("UIApplication") sharedApplication] setNetworkActivityIndicatorVisible:flags & 1]; break; }
        case M_SAY: alert("DoubleSix Web", s); break;
        case M_SCROLLED: { CGPoint o = {m.a, m.b}; if (m.b + H > ph) { ph = m.b + H; size(); } sentx = m.a; senty = m.b; if (![page isTracking]) { moving = 1; [page setContentOffset:o animated:0]; moving = 0; } break; }
    }
    free(s);
}
static void start(void);
static void ended(int st) {
    if (sock >= 0) close(sock); sock = -1; pid = 0; waiting = 0; [[C("UIApplication") sharedApplication] setNetworkActivityIndicatorVisible:0]; char b[200];
    if (st >> 8 == 127 && !(st & 127)) snprintf(b, sizeof b, "The web engine could not be started."); else if (st & 127) snprintf(b, sizeof b, "The web engine was stopped by signal %d.", st & 127); else snprintf(b, sizeof b, "The web engine stopped (%d).", st >> 8);
    note("%s", b); strcat(b, "\n\nTap Log to see why, or Reload to start it again."); [stopb setEnabled:0]; alert("DoubleSix Web", b); strcpy(want, tries++ || !url[0] ? "about:home" : url);
}
static int rd(int f, void *p, size_t n) { char *b = p; while (n) { ssize_t k = read(f, b, n); if (k < 0 && errno == EINTR) continue; if (k <= 0) return -1; b += k; n -= k; } return 0; }
typedef struct { int fd; pid_t pid; } Child;
static void *reader(void *x) {
    Child c = *(Child *)x; free(x);
    for (;;) { Msg m; if (rd(c.fd, &m, sizeof m) || m.magic != MAGIC || m.len > MAXTEXT) break; char *s = calloc(m.len + 1, 1); if (m.len && rd(c.fd, s, m.len)) break; dispatch_async(dispatch_get_main_queue(), ^{ got(m, s); }); }
    int st = 0; while (waitpid(c.pid, &st, 0) < 0 && errno == EINTR) {} dispatch_async(dispatch_get_main_queue(), ^{ ended(st); }); return 0;
}
static void start(void) {
    int s[2]; if (socketpair(AF_UNIX, SOCK_STREAM, 0, s)) { note("socketpair: %s", strerror(errno)); return; } if (s[1] < 10) { int k = fcntl(s[1], F_DUPFD, 10); close(s[1]); s[1] = k; } fcntl(s[0], F_SETFD, FD_CLOEXEC); int one = 1; setsockopt(s[0], SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
    char exe[1100]; snprintf(exe, sizeof exe, "%s/doublesix_web", dir); char *av[] = {exe, "3", dir, 0}, *ev[] = {"HOME=/var/mobile", "CFFIXED_USER_HOME=/var/mobile", "USER=mobile", "PATH=/usr/bin:/bin", "TMPDIR=/var/tmp", 0};
    posix_spawn_file_actions_t a; posix_spawn_file_actions_init(&a); posix_spawn_file_actions_addopen(&a, 0, "/dev/null", O_RDONLY, 0); posix_spawn_file_actions_addopen(&a, 1, "/dev/null", O_WRONLY, 0); posix_spawn_file_actions_adddup2(&a, lg, 2);
    posix_spawn_file_actions_adddup2(&a, s[1], 3);
    posix_spawnattr_t t; posix_spawnattr_init(&t); posix_spawnattr_setflags(&t, 0x4000);   // no other file of ours stays open in it
    int e = posix_spawn(&pid, exe, &a, &t, av, ev); posix_spawn_file_actions_destroy(&a); posix_spawnattr_destroy(&t); close(s[1]);
    if (e) { note("the engine did not start: %s", strerror(e)); close(s[0]); sock = -1; pid = 0; char b[200]; snprintf(b, sizeof b, "The web engine did not start: %s", strerror(e)); alert("DoubleSix Web", b); return; }
    note("engine %d", pid); sock = s[0]; waiting = sentx = senty = 0; Child *c = malloc(sizeof *c); c->fd = s[0]; c->pid = pid; pthread_t h; pthread_create(&h, 0, reader, c); pthread_detach(h);
}
static void load(const char *u) { snprintf(want, sizeof want, "%s", u); CGPoint z = {0, 0}; moving = 1; [page setContentOffset:z animated:0]; moving = 0; sentx = senty = 0; if (sock < 0) start(); else post(M_LOAD, 0, 0, 0, want); }
@interface DSWeb : NSObject
@end
@implementation DSWeb
- (BOOL)application:(id)a didFinishLaunchingWithOptions:(id)o {
    id scr = [C("UIScreen") mainScreen]; CGRect b = [scr bounds], f = [scr applicationFrame]; px = [scr scale]; if (px < 1) px = 1; if (px > 3) px = 3; W = f.size.width; H = f.size.height - 88; pw = W; ph = H; float w = W;
    note("iOS %s, screen %g x %g, page %d x %d, %d pixels in a point", [[[C("UIDevice") currentDevice] systemVersion] UTF8String], b.size.width, b.size.height, W, H, px);
    win = [[C("UIWindow") alloc] initWithFrame:b]; id vc = [C("UIViewController") new], v = [vc view]; [v setFrame:f]; [win setRootViewController:vc]; [v setBackgroundColor:[C("UIColor") whiteColor]];
    page = [[C("UIScrollView") alloc] initWithFrame:rect(0, 44, w, H)]; [page setBackgroundColor:[C("UIColor") scrollViewTexturedBackgroundColor]]; [page setDelegate:self]; [page setAlwaysBounceVertical:1]; picture = [[C("UIImageView") alloc] initWithFrame:rect(0, 0, w, H)]; [picture setBackgroundColor:[C("UIColor") whiteColor]]; [page addSubview:picture]; size();
    id g = [[C("UITapGestureRecognizer") alloc] initWithTarget:self action:@selector(tap:)]; [page addGestureRecognizer:g]; [v addSubview:page];
    bar = [[C("UIToolbar") alloc] initWithFrame:rect(0, 0, w, 44)]; [v addSubview:bar]; field = [[C("UITextField") alloc] initWithFrame:rect(8, 7, w - 16, 30)]; [field setBorderStyle:3]; [field setPlaceholder:@"Address or search"]; [field setKeyboardType:0]; [field setReturnKeyType:1]; [field setAutocapitalizationType:0]; [field setAutocorrectionType:1]; [field setClearButtonMode:1]; [field setContentVerticalAlignment:0]; [field setFont:[C("UIFont") systemFontOfSize:15]]; [field setDelegate:self]; [v addSubview:field];
    tools = [[C("UIToolbar") alloc] initWithFrame:rect(0, 44 + H, w, 44)];
#define SYS(n, s) [[C("UIBarButtonItem") alloc] initWithBarButtonSystemItem:n target:self action:@selector(s)]
#define TXT(n, s) [[C("UIBarButtonItem") alloc] initWithTitle:n style:1 target:self action:@selector(s)]
    backb = TXT(@"\u25C0", back:); fwdb = TXT(@"\u25B6", forward:); stopb = SYS(14, stop:); [backb setEnabled:0]; [fwdb setEnabled:0]; [stopb setEnabled:0];
    [tools setItems:[C("NSArray") arrayWithObjects:backb, SYS(5, none:), fwdb, SYS(5, none:), SYS(13, reload:), SYS(5, none:), stopb, SYS(5, none:), TXT(@"Home", home:), SYS(5, none:), TXT(@"Log", log:), 0]]; [v addSubview:tools];
    [win makeKeyAndVisible]; start(); return 1;
}
- (void)none:(id)s {}
- (void)tap:(id)g { if ([field isFirstResponder]) { [field resignFirstResponder]; return; } CGPoint p = [g locationInView:page]; int x = p.x - posx, y = p.y - posy; if (x >= 0 && y >= 0 && x < W && y < H) post(M_TAP, x, y, 0, 0); }
- (void)scrollViewDidScroll:(id)s { if (s == page && !moving) scrolled(); }
- (void)back:(id)s { post(M_BACK, 0, 0, 0, 0); }
- (void)forward:(id)s { post(M_FORWARD, 0, 0, 0, 0); }
- (void)stop:(id)s { post(M_STOP, 0, 0, 0, 0); }
- (void)reload:(id)s { if (sock < 0) start(); else if (!strcmp(url, "about:home")) load(url); else post(M_RELOAD, 0, 0, 0, 0); }
- (void)home:(id)s { load("about:home"); }
- (void)textFieldDidBeginEditing:(id)f { dispatch_async(dispatch_get_main_queue(), ^{ [field selectAll:0]; }); }
- (BOOL)textFieldShouldReturn:(id)f {
    [f resignFirstResponder]; const char *t = [[f text] UTF8String]; if (!t) return 1; while (*t == ' ') t++; if (!*t) return 1; char b[6000]; size_t n = strlen(t); while (n && t[n - 1] == ' ') n--;
    if (strstr(t, "://") || !strncmp(t, "about:", 6) || !strncmp(t, "data:", 5)) snprintf(b, sizeof b, "%.*s", (int)n, t);
    else if (memchr(t, '.', n) && !memchr(t, ' ', n)) snprintf(b, sizeof b, "https://%.*s", (int)n, t);
    else { snprintf(b, sizeof b, "%.*s", (int)n, t); id q = (id)CFURLCreateStringByAddingPercentEscapes(0, STR(b), 0, @"&=+?#/%:;,", 0x08000100); snprintf(b, sizeof b, "https://html.duckduckgo.com/html/?q=%s", [q UTF8String]); [q release]; }
    load(b); return 1;
}
// the log: on the screen, and to copy
- (void)log:(id)s {
    if (logv) { [self logdone:0]; return; } int f = open(LOG_PATH, O_RDONLY); struct stat z; size_t n = 0; char *b = calloc(60001, 1); if (f >= 0 && !fstat(f, &z)) { lseek(f, z.st_size > 60000 ? z.st_size - 60000 : 0, SEEK_SET); ssize_t k = read(f, b, 60000); if (k > 0) n = k; } if (f >= 0) close(f);
    for (size_t i = 0; i < n; i++) if ((unsigned char)b[i] > 126 || !b[i]) b[i] = '?';
    logv = [[C("UIView") alloc] initWithFrame:rect(0, 44, W, H)]; id t = [[C("UITextView") alloc] initWithFrame:rect(0, 44, W, H - 44)], r = [[C("UIToolbar") alloc] initWithFrame:rect(0, 0, W, 44)]; [t setEditable:0]; [t setFont:[C("UIFont") fontWithName:@"Courier" size:10]]; [t setText:STR(b)]; free(b);
    [r setItems:[C("NSArray") arrayWithObjects:TXT(@"Copy log", logcopy:), SYS(5, none:), SYS(0, logdone:), 0]]; [logv addSubview:r]; [logv addSubview:t]; [t release]; [r release]; [[page superview] addSubview:logv]; objc_setAssociatedObject(logv, &logv, t, OBJC_ASSOCIATION_ASSIGN);
    NSRange e = {[[t text] length], 0}; [t scrollRangeToVisible:e];
}
- (void)logcopy:(id)s { [[C("UIPasteboard") generalPasteboard] setString:[objc_getAssociatedObject(logv, &logv) text]]; alert("DoubleSix Web", "The log is copied. Paste it into Notes, Mail or Messages."); }
- (void)logdone:(id)s { [logv removeFromSuperview]; [logv release]; logv = 0; }
- (void)applicationDidEnterBackground:(id)a { paused = 1; post(M_PAUSE, 1, 0, 0, 0); }
- (void)applicationWillEnterForeground:(id)a { paused = 0; post(M_PAUSE, 0, 0, 0, 0); }
- (void)applicationDidReceiveMemoryWarning:(id)a { note("memory is low"); post(M_MEMORY, 0, 0, 0, 0); }
- (void)applicationWillTerminate:(id)a { if (pid > 0) kill(pid, SIGKILL); }
@end
int main(int argc, char **argv) {
    signal(SIGPIPE, SIG_IGN); mkdir("/private/var/mobile/Library/Logs", 0755); rename(LOG_PATH, LOG_PATH ".old"); lg = open(LOG_PATH, O_WRONLY | O_CREAT | O_APPEND, 0644); if (lg >= 0) { int k = fcntl(lg, F_DUPFD, 10); if (k >= 0) { close(lg); lg = k; } fcntl(lg, F_SETFD, FD_CLOEXEC); }
    char *e = strrchr(argv[0], '/'); snprintf(dir, sizeof dir, "%.*s", e ? (int)(e - argv[0]) : 1, e ? argv[0] : "."); if (dir[0] != '/') strcpy(dir, "/Applications/DoubleSixWeb.app");
    int f = open(FB_PATH, O_RDWR | O_CREAT, 0600); if (f < 0 || ftruncate(f, 16 << 20) || (fb = mmap(0, 16 << 20, PROT_READ, MAP_SHARED, f, 0)) == MAP_FAILED) { note("no memory for the picture: %s", strerror(errno)); return 1; } close(f);
    return UIApplicationMain(argc, argv, 0, @"DSWeb");
}
