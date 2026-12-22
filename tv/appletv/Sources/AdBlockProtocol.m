#import "AdBlockProtocol.h"

static NSSet<NSString *> *gDomains;
static NSRegularExpression *gPaths;
static BOOL gOn = YES;
static NSInteger gBlocked = 0;

@implementation AdBlockProtocol
+ (void)load {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *p = [[NSBundle mainBundle] pathForResource:@"blocklist" ofType:@"txt"];
        NSString *s = p ? [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil] : @"";
        NSMutableSet *set = [NSMutableSet setWithCapacity:90000];
        [s enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) { if (line.length) [set addObject:line]; }];
        gDomains = set;
    });
    gPaths = [NSRegularExpression regularExpressionWithPattern:
        @"(lbnet\\.top/st/|lbnet\\.top/liveball/img/bc/|/stawki|/catfish/|/branding/|creative_id=|liveball\\.sx/albert|doubleclick\\.net|googlesyndication|/pagead/|popunder)"
        options:NSRegularExpressionCaseInsensitive error:nil];
    gOn = ![[NSUserDefaults standardUserDefaults] boolForKey:@"adblockOff"];
}
+ (void)setEnabled:(BOOL)on { gOn = on; [[NSUserDefaults standardUserDefaults] setBool:!on forKey:@"adblockOff"]; }
+ (BOOL)enabled { return gOn; }
+ (NSInteger)blockedCount { return gBlocked; }

static BOOL hostBlocked(NSString *h) {
    if (!gDomains || !h.length) return NO;
    h = h.lowercaseString;
    // свої сайти і їхні CDN не чіпаємо
    for (NSString *ok in @[@"rezka", @"hdrezka", @"liveball", @"lbnet.top", @"balllive", @"192.168.", @"googlevideo", @"apple.com"])
        if ([h containsString:ok]) return NO;
    while (h.length) {
        if ([gDomains containsObject:h]) return YES;
        NSRange r = [h rangeOfString:@"."];
        if (r.location == NSNotFound) break;
        h = [h substringFromIndex:r.location + 1];
    }
    return NO;
}

+ (BOOL)canInitWithRequest:(NSURLRequest *)req {
    if (!gOn) return NO;
    NSURL *u = req.URL;
    if (![u.scheme hasPrefix:@"http"]) return NO;
    NSString *abs = u.absoluteString;
    if ([gPaths firstMatchInString:abs options:0 range:NSMakeRange(0, abs.length)]) return YES;
    return hostBlocked(u.host);
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)r { return r; }
- (void)startLoading {
    gBlocked++;
    [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];
}
- (void)stopLoading {}
@end
