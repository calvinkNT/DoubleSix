// net.m: http and https for the web engine, by curl and mbedTLS. iOS 10's own needs services that iOS 6 does not have, and ends at TLS 1.2.
// GPL-2.0-or-later, see LICENSE
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <curl/curl.h>
#include <mbedtls/ssl.h>
#include <psa/crypto.h>
#include "web.h"
int is_webp(const void *p, size_t n); void *webp_to_png(const void *data, size_t size, size_t *got); char *css_older(const char *s, size_t n, size_t *got);
extern void *dispatch_get_global_queue(long priority, unsigned long flags); extern void dispatch_async(void *queue, void (^block)(void));
@interface NSObject (net)
+ (BOOL)registerClass:(Class)c; + (void)setSharedURLCache:(id)c; - (id)initWithMemoryCapacity:(NSUInteger)m diskCapacity:(NSUInteger)d diskPath:(NSString *)p; + (id)currentThread; - (NSString *)scheme; - (id)URL; - (NSString *)absoluteString; - (NSString *)HTTPMethod; - (id)allHTTPHeaderFields; - (id)HTTPBody; - (id)HTTPBodyStream; - (const void *)bytes; - (void)open; - (void)close; - (NSInteger)read:(uint8_t *)b maxLength:(NSUInteger)n; - (NSString *)lowercaseString;
- (id)client; - (id)absoluteURL; - (id)request; + (id)URLWithString:(NSString *)s relativeToURL:(id)u; + (id)dataWithBytes:(const void *)p length:(NSUInteger)n; - (id)initWithURL:(id)u statusCode:(NSInteger)c HTTPVersion:(NSString *)v headerFields:(id)h; + (id)requestWithURL:(id)u; - (void)setHTTPMethod:(NSString *)m; - (void)setHTTPBody:(id)b; - (void)setValue:(NSString *)v forHTTPHeaderField:(NSString *)f;
- (void)URLProtocol:(id)p didReceiveResponse:(id)r cacheStoragePolicy:(NSUInteger)c; - (void)URLProtocol:(id)p didLoadData:(id)d; - (void)URLProtocolDidFinishLoading:(id)p; - (void)URLProtocol:(id)p didFailWithError:(id)e; - (void)URLProtocol:(id)p wasRedirectedToRequest:(id)q redirectResponse:(id)r;
+ (id)errorWithDomain:(NSString *)d code:(NSInteger)c userInfo:(id)i; + (id)dictionaryWithObject:(id)o forKey:(id)k; - (id)mutableCopy; + (id)sharedHTTPCookieStorage; - (id)cookiesForURL:(id)u; + (id)requestHeaderFieldsWithCookies:(id)c; + (id)cookiesWithResponseHeaderFields:(id)h forURL:(id)u; - (void)setCookies:(id)c forURL:(id)u mainDocumentURL:(id)m; - (id)mainDocumentURL;
@end
typedef struct Load { id proto, url, req, thread; CURL *c; struct curl_slist *h; id next_req; char *body; size_t bodylen; NSMutableDictionary *head; char version[16], *to; long status; int responded, gone, redirected, picture, css, began; char *webp; size_t webplen; char err[CURL_ERROR_SIZE]; struct Load *next; } Load;
static CURLM *multi; static pthread_mutex_t lk = PTHREAD_MUTEX_INITIALIZER; static Load *fresh; static mbedtls_x509_crt roots; static char key;
// one thing for the thread that asked: what happened to a load
@interface DSStep : NSObject { @public Load *l; int what; id x, y; }
- (void)go;
@end
@interface NSObject (sel)
- (id)performSelector:(SEL)s withObject:(id)o;
@end
static void tell(Load *l, int what, id x, id y) { DSStep *s = [DSStep new]; s->l = l; s->what = what; s->x = [x retain]; s->y = [y retain]; [s performSelector:@selector(go) onThread:l->thread withObject:0 waitUntilDone:0]; [s release]; }
enum { RESPONSE, DATA, DONE, FAIL, REDIRECT };
@implementation DSStep
- (void)go {
    id p = l->proto, c = [p client];
    if (!l->gone) switch (what) {
        case RESPONSE: [c URLProtocol:p didReceiveResponse:x cacheStoragePolicy:2]; break;
        case DATA: [c URLProtocol:p didLoadData:x]; break;
        case DONE: [c URLProtocolDidFinishLoading:p]; break;
        case FAIL: [c URLProtocol:p didFailWithError:x]; break;
        case REDIRECT: [c URLProtocol:p wasRedirectedToRequest:x redirectResponse:y]; break;
    }
    [x release]; [y release];
    if (what == DONE || what == FAIL || what == REDIRECT) { l->c = 0; objc_setAssociatedObject(p, &key, 0, OBJC_ASSOCIATION_ASSIGN); [l->url release]; [l->req release]; [l->thread release]; [l->head release]; free(l->body); free(l->to); free(l->webp); free(l); [p release]; }
}
@end
static id response(Load *l) { return [[[C("NSHTTPURLResponse") alloc] initWithURL:l->url statusCode:l->status HTTPVersion:STR(l->version) headerFields:l->head] autorelease]; }
static size_t onhead(char *b, size_t a, size_t n, void *u) {
    Load *l = u; size_t all = n *= a; void *pool = objc_autoreleasePoolPush(); char *s = malloc(n + 1); memcpy(s, b, n); s[n] = 0; while (n && (s[n - 1] == '\n' || s[n - 1] == '\r')) s[--n] = 0;
    if (!strncmp(s, "HTTP/", 5)) { [l->head release]; l->head = [NSMutableDictionary new]; free(l->to); l->to = 0; snprintf(l->version, sizeof l->version, "%.*s", (int)strcspn(s, " "), s); }
    else if (n) {
        char *v = strchr(s, ':');
        if (v) {
            *v++ = 0; v += strspn(v, " \t"); NSString *k = STR(s), *t = STR(v); if (!t) { for (char *q = v; *q; q++) if (*q & 0x80) *q = '?'; t = STR(v); }
            if (!strcasecmp(s, "location")) { free(l->to); l->to = strdup(v); }
            if (k && t && strcasecmp(s, "content-encoding") && strcasecmp(s, "content-length") && strcasecmp(s, "transfer-encoding")) { id old = [l->head objectForKey:k]; if (old) { char *j; asprintf(&j, "%s, %s", [old UTF8String], v); t = STR(j); free(j); } if (t) [l->head setObject:t forKey:k]; }
        }
    } else {
        curl_easy_getinfo(l->c, CURLINFO_RESPONSE_CODE, &l->status);
        if (l->status >= 200) {
            id ck = [C("NSHTTPCookie") cookiesWithResponseHeaderFields:l->head forURL:l->url]; if ([ck count]) [[C("NSHTTPCookieStorage") sharedHTTPCookieStorage] setCookies:ck forURL:l->url mainDocumentURL:[l->req mainDocumentURL]];
            int r = l->status; id u = l->to && (r == 301 || r == 302 || r == 303 || r == 307 || r == 308) ? [[C("NSURL") URLWithString:STR(l->to) relativeToURL:l->url] absoluteURL] : 0;
            if (u) {
                id q = [[l->req mutableCopy] autorelease]; [q performSelector:sel_registerName("setURL:") withObject:u];
                if (l->status == 303 || ((l->status == 301 || l->status == 302) && ![[l->req HTTPMethod] isEqualToString:@"GET"] && ![[l->req HTTPMethod] isEqualToString:@"HEAD"])) { [q setHTTPMethod:@"GET"]; [q setHTTPBody:0]; [q setValue:0 forHTTPHeaderField:@"Content-Type"]; [q setValue:0 forHTTPHeaderField:@"Content-Length"]; }
                [q setValue:0 forHTTPHeaderField:@"Cookie"]; [q setValue:0 forHTTPHeaderField:@"Host"]; l->redirected = 1; l->next_req = [q retain];
            } else {
                const char *y = [[l->head objectForKey:@"Content-Type"] UTF8String]; l->picture = !y || !strncasecmp(y, "image/", 6) || !strncasecmp(y, "application/octet", 17) || !strncasecmp(y, "binary/", 7);
                l->css = y && !strncasecmp(y, "text/css", 8);
                if (y && !strncasecmp(y, "image/webp", 10)) [l->head setObject:@"image/png" forKey:@"Content-Type"]; else if (y && (!strncasecmp(y, "image/avif", 10) || !strncasecmp(y, "image/jxl", 9))) say("net: %s: a kind of picture iOS 10 cannot show: %s", [[l->url absoluteString] UTF8String], y);
                if (r >= 400) say("net: %s: the server answered %d", [[l->url absoluteString] UTF8String], r);
                l->responded = 1; tell(l, RESPONSE, response(l), 0); }
        }
    }
    free(s); objc_autoreleasePoolPop(pool); return l->redirected ? 0 : all;   // 0 stops a redirected load: the web engine asks again itself
}
static size_t onbody(char *b, size_t a, size_t n, void *u) {
    Load *l = u; if (l->gone) return 0;
    if (!l->began++ && (l->css || (l->picture && is_webp(b, a * n)))) { l->webp = malloc(1); l->webplen = 0; }
    if (l->webp) { char *t = l->webplen + a * n > 32 << 20 ? 0 : realloc(l->webp, l->webplen + a * n); if (!t) return 0; memcpy(t + l->webplen, b, a * n); l->webp = t; l->webplen += a * n; return a * n; }
    void *pool = objc_autoreleasePoolPush(); tell(l, DATA, [C("NSData") dataWithBytes:b length:a * n], 0); objc_autoreleasePoolPop(pool); return a * n; }
static int onprogress(void *u, curl_off_t a, curl_off_t b, curl_off_t c, curl_off_t d) { return ((Load *)u)->gone; }
static CURLcode onssl(CURL *c, void *conf, void *u) { mbedtls_ssl_conf_ca_chain(conf, &roots, 0); return CURLE_OK; }   // the certificates are read once, not for every connection
int mbedtls_hardware_poll(void *d, unsigned char *o, size_t n, size_t *got) { arc4random_buf(o, n); *got = n; return 0; }
#ifdef TEST
#define TRACE(w, l) do { if (getenv("DOUBLESIX_TRACE")) say("%s %p %ld %s%s", w, l, l->status, [[l->url absoluteString] UTF8String], l->gone ? " GONE" : ""); } while (0)
#else
#define TRACE(w, l) do {} while (0)
#endif
static void begin(Load *l) {
    CURL *c = l->c = curl_easy_init(); id q = l->req; const char *m = [[q HTTPMethod] UTF8String]; if (!m) m = "GET";
#define O(k, v) curl_easy_setopt(c, CURLOPT_##k, v)
    O(URL, [[l->url absoluteString] UTF8String]); O(PRIVATE, l); O(NOSIGNAL, 1L); O(ERRORBUFFER, l->err); O(HEADERFUNCTION, onhead); O(HEADERDATA, l); O(WRITEFUNCTION, onbody); O(WRITEDATA, l); O(NOPROGRESS, 0L); O(XFERINFOFUNCTION, onprogress); O(XFERINFODATA, l);
    O(ACCEPT_ENCODING, ""); O(CONNECTTIMEOUT, 30L); O(LOW_SPEED_LIMIT, 1L); O(LOW_SPEED_TIME, 60L); O(SSL_CTX_FUNCTION, onssl); O(CAINFO, NULL); O(CAPATH, NULL); O(PROTOCOLS_STR, "http,https"); O(BUFFERSIZE, 65536L); O(PIPEWAIT, 0L);
#ifdef TEST
    if (getenv("DOUBLESIX_PROXY")) O(PROXY, getenv("DOUBLESIX_PROXY"));   // for the emulator
#endif
    if (!strcmp(m, "HEAD")) O(NOBODY, 1L);
    else if (l->body || !strcmp(m, "POST")) { O(POST, 1L); O(POSTFIELDSIZE_LARGE, (curl_off_t)l->bodylen); O(POSTFIELDS, l->body ? l->body : ""); O(CUSTOMREQUEST, m); }
    else if (strcmp(m, "GET")) O(CUSTOMREQUEST, m);
    id h = [q allHTTPHeaderFields], k = [h allKeys]; int ck = 0; l->h = curl_slist_append(l->h, "Expect:");
    for (NSUInteger i = 0; i < [k count]; i++) {
        const char *n = [[k objectAtIndex:i] UTF8String], *v = [[h objectForKey:[k objectAtIndex:i]] UTF8String]; if (!n || !v || !strcasecmp(n, "accept-encoding") || !strcasecmp(n, "content-length")) continue;
        if (!strcasecmp(n, "cookie")) ck = 1;
        char *j; asprintf(&j, *v ? "%s: %s" : "%s;", n, v); l->h = curl_slist_append(l->h, j); free(j);
    }
    if (!ck) { id j = [[C("NSHTTPCookieStorage") sharedHTTPCookieStorage] cookiesForURL:l->url]; const char *v = [j count] ? [[[C("NSHTTPCookie") requestHeaderFieldsWithCookies:j] objectForKey:@"Cookie"] UTF8String] : 0; if (v) O(COOKIE, v); }
    O(HTTPHEADER, l->h); curl_multi_add_handle(multi, c); TRACE("begin", l);
}
static void end(Load *l, CURLcode e) {
    TRACE("end", l);
    void *pool = objc_autoreleasePoolPush(); curl_multi_remove_handle(multi, l->c); curl_easy_cleanup(l->c); curl_slist_free_all(l->h); l->h = 0;
    if (l->redirected && !l->gone) tell(l, REDIRECT, [l->next_req autorelease], response(l));
    else if (!e && l->responded && l->webp) dispatch_async(dispatch_get_global_queue(0, 0), ^{
        void *q = objc_autoreleasePoolPush(); size_t n = 0; void *png = l->gone ? 0 : l->css ? css_older(l->webp, l->webplen, &n) : webp_to_png(l->webp, l->webplen, &n); if (!l->css && !png && !l->gone) say("net: %s: this WebP picture cannot be read", [[l->url absoluteString] UTF8String]);
        if (png) tell(l, DATA, [C("NSData") dataWithBytes:png length:n], 0); free(png); tell(l, DONE, 0, 0); objc_autoreleasePoolPop(q);
    });
    else if (!e && l->responded) tell(l, DONE, 0, 0);
    else {
        const char *t = l->err[0] ? l->err : curl_easy_strerror(e); if (!l->gone) say("net: %s: %d %s", [[l->url absoluteString] UTF8String], e, t);
        int c = e == CURLE_COULDNT_RESOLVE_HOST ? -1003 : e == CURLE_COULDNT_CONNECT ? -1004 : e == CURLE_OPERATION_TIMEDOUT ? -1001 : e == CURLE_PEER_FAILED_VERIFICATION ? -1202 : e == CURLE_SSL_CONNECT_ERROR ? -1200 : l->gone ? -999 : -1005;
        tell(l, FAIL, [C("NSError") errorWithDomain:@"NSURLErrorDomain" code:c userInfo:[C("NSDictionary") dictionaryWithObject:STR(t) forKey:@"NSLocalizedDescription"]], 0);
    }
    objc_autoreleasePoolPop(pool);
}
static void *netthread(void *x) {
    pthread_setname_np("net");
    for (;;) {
        pthread_mutex_lock(&lk); Load *l = fresh; fresh = 0; pthread_mutex_unlock(&lk);
        while (l) { Load *n = l->next; void *pool = objc_autoreleasePoolPush(); begin(l); objc_autoreleasePoolPop(pool); l = n; }
        int run = 0, left; curl_multi_perform(multi, &run); CURLMsg *m;
        while ((m = curl_multi_info_read(multi, &left))) if (m->msg == CURLMSG_DONE) { Load *d; CURLcode e = m->data.result; curl_easy_getinfo(m->easy_handle, CURLINFO_PRIVATE, &d); end(d, e); }
        curl_multi_poll(multi, 0, 0, run ? 1000 : 60000, 0);
    }
    return 0;
}
// ---- our NSURLProtocol
static BOOL caninit(id s, SEL c, id q) { NSString *k = [[[q URL] scheme] lowercaseString]; return [k isEqualToString:@"http"] || [k isEqualToString:@"https"]; }
static id canon(id s, SEL c, id q) { return q; }
static void startl(id p, SEL c) {
    Load *l = calloc(1, sizeof *l); id q = [p request], b = [q HTTPBody], st; l->proto = [p retain]; l->req = [q retain]; l->url = [[q URL] retain]; l->thread = [[C("NSThread") currentThread] retain];
    if (b) { l->bodylen = [b length]; l->body = malloc(l->bodylen + 1); memcpy(l->body, [b bytes], l->bodylen); }
    else if ((st = [q HTTPBodyStream])) { size_t cap = 65536; l->body = malloc(cap); [st open]; NSInteger n; while ((n = [st read:(uint8_t *)l->body + l->bodylen maxLength:cap - l->bodylen]) > 0) if ((l->bodylen += n) > cap / 2) l->body = realloc(l->body, cap *= 2); [st close]; }
    objc_setAssociatedObject(p, &key, (id)l, OBJC_ASSOCIATION_ASSIGN);
    pthread_mutex_lock(&lk); Load **e = &fresh; while (*e) e = &(*e)->next; *e = l; pthread_mutex_unlock(&lk); curl_multi_wakeup(multi);
}
static void stopl(id p, SEL c) { Load *l = (Load *)objc_getAssociatedObject(p, &key); if (l) { l->gone = 1; curl_multi_wakeup(multi); } }
void net_start(void) {
    [C("NSURLCache") setSharedURLCache:[[C("NSURLCache") alloc] initWithMemoryCapacity:2 << 20 diskCapacity:1 << 20 diskPath:@"doublesix_web"]];
    char p[1100]; snprintf(p, sizeof p, "%s/cacert.pem", cadir); mbedtls_x509_crt_init(&roots); psa_crypto_init(); int e = mbedtls_x509_crt_parse_file(&roots, p); if (e) say("net: certificates: %d", e);
    curl_global_init(CURL_GLOBAL_DEFAULT); multi = curl_multi_init(); curl_multi_setopt(multi, CURLMOPT_MAX_HOST_CONNECTIONS, 6L); curl_multi_setopt(multi, CURLMOPT_MAX_TOTAL_CONNECTIONS, 24L);
    Class k = objc_allocateClassPair(objc_getClass("NSURLProtocol"), "DSWebProtocol", 0), m = object_getClass(k);
    class_addMethod(m, sel_registerName("canInitWithRequest:"), (IMP)caninit, "B@:@"); class_addMethod(m, sel_registerName("canonicalRequestForRequest:"), (IMP)canon, "@@:@"); class_addMethod(k, sel_registerName("startLoading"), (IMP)startl, "v@:"); class_addMethod(k, sel_registerName("stopLoading"), (IMP)stopl, "v@:");
    objc_registerClassPair(k); [C("NSURLProtocol") registerClass:k]; pthread_t t; pthread_create(&t, 0, netthread, 0); pthread_detach(t);
}
