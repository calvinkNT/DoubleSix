// test_bag.m: which of the Store's setup lists count as Apple's
#import "ASFXStoreCompatibility.h"
void ASFXLog(NSString *f, ...) {} void ASFXWriteDebugLog(NSString *f, ...) {} BOOL ASFXDebugLogEnabled(void) { return NO; }
static int bad; static void ok(BOOL b, NSString *what) { if (!b) { bad++; fprintf(stderr, "FAILED: %s\n", what.UTF8String); } }
static NSDictionary *list(id login, id buy) {
    NSMutableDictionary *d = [@{@"storeFrontId": @"143441"} mutableCopy]; if (login) d[@"authenticateAccount"] = login; if (buy) d[@"buyProduct"] = buy;
    return @{@"bag": [NSPropertyListSerialization dataWithPropertyList:d format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL], @"certs": @[[@"damaged" dataUsingEncoding:4]], @"signature": [NSData data]}; }
int main(void) { @autoreleasepool {
    NSString *l = @"https://auth.itunes.apple.com/auth/v1/native/fast", *b = @"https://buy.itunes.apple.com/WebObjects/MZBuy.woa/wa/buyProduct"; NSURL *(^u)(NSString *) = ^(NSString *s) { return [NSURL URLWithString:s]; }; NSURL *a = u(@"https://init.itunes.apple.com/bag.xml?ix=2");
    NSDictionary *g = ASFXStoreBagFromApple(list(l, b), a);
    ok([g[@"authenticateAccount"] isEqual:@"https://buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/authenticate"] && [g[@"buyProduct"] isEqual:b] && [g[@"storeFrontId"] isEqual:@"143441"], @"Apple's list");
    for (NSString *s in @[@"http://init.itunes.apple.com/bag.xml", @"https://160.251.176.244/bag.xml", @"https://init.itunes.apple.com.example.org/bag.xml", @"https://evilitunes.apple.com/bag.xml", @"https://example.org/init.itunes.apple.com", @"https://itunes.apple.com@example.org/bag.xml"]) ok(!ASFXStoreBagFromApple(list(l, b), u(s)), s);
    ok(!ASFXStoreBagFromApple(list(l, b), nil), @"no address");
    ok(!ASFXStoreBagFromApple(list(@"https://example.org/login", b), a), @"sign-in elsewhere"); ok(!ASFXStoreBagFromApple(list(@"http://auth.itunes.apple.com/x", b), a), @"sign-in without https");
    ok(!ASFXStoreBagFromApple(list(l, @"https://example.org/buy"), a), @"purchase elsewhere"); ok(!ASFXStoreBagFromApple(list(nil, b), a), @"no sign-in"); ok(!ASFXStoreBagFromApple(list(@[l], b), a), @"sign-in is not text");
    ok(!ASFXStoreBagFromApple(@{}, a), @"empty"); ok(!ASFXStoreBagFromApple((id)@"x", a), @"not a list"); ok(!ASFXStoreBagFromApple(@{@"bag": [@"junk" dataUsingEncoding:4]}, a), @"junk");
    for (NSString *s in @[@"http://ax.init.itunes.apple.com/bag.xml?ix=2", @"http://phobos.apple.com/bag.xml?ix=2", @"https://phobos.apple.com/bag.xml?ix=2"]) ok([ASFXStoreURLForRequest(u(s)) isEqual:a], s);
    for (NSString *s in @[@"http://a1.phobos.apple.com/us/r1000/x.ipa", @"https://buy.itunes.apple.com/x"]) ok([ASFXStoreURLForRequest(u(s)) isEqual:u(s)], s);
    if (!bad) puts("the Store's setup list: all right"); return bad != 0;
} }
