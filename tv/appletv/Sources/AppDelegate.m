#import "AppDelegate.h"
#import "SiteViewController.h"
#import "AdBlockProtocol.h"

@implementation AppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    // Сайти бачать звичайний Safari на Mac: так вони віддають повні версії сторінок
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{ @"UserAgent":
        @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15" }];
    [NSURLProtocol registerClass:[AdBlockProtocol class]];
    NSURLCache *cache = [[NSURLCache alloc] initWithMemoryCapacity:48 * 1024 * 1024 diskCapacity:256 * 1024 * 1024 diskPath:@"web"];
    [NSURLCache setSharedURLCache:cache];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [SiteViewController new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
