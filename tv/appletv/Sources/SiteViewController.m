#import "SiteViewController.h"
#import "AdBlockProtocol.h"
#import <AVKit/AVKit.h>
#import <QuartzCore/QuartzCore.h>

// Рушій сторінок (UIWebView) є на Apple TV, але схований від застосунків, тож беремо його за назвою.
@protocol TVWeb <NSObject>
- (void)loadRequest:(NSURLRequest *)r;
- (void)loadHTMLString:(NSString *)html baseURL:(NSURL *)base;
- (NSString *)stringByEvaluatingJavaScriptFromString:(NSString *)s;
- (void)goBack;
- (BOOL)canGoBack;
- (void)reload;
- (NSURLRequest *)request;
- (UIScrollView *)scrollView;
@end

@interface SiteViewController () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIView<TVWeb> *web;
@property (nonatomic, strong) UIImageView *cursor;
@property (nonatomic, strong) UILabel *toastLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) CADisplayLink *link;
@property (nonatomic, strong) NSString *injectJS;
@property (nonatomic, copy) NSString *siteURL, *siteName, *proxyHost, *proxyBase;
@end

@implementation SiteViewController {
    CGPoint _c;                 // курсор у точках екрана
    NSMutableDictionary<NSNumber *, NSNumber *> *_held;   // стрілка → коли натиснули
    CFTimeInterval _last;
    CGPoint _lastPan;
    BOOL _pointer;
    NSTimeInterval _lastHover;
    NSInteger _injectTicks;
}

#pragma mark - Запуск

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.09 alpha:1];
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    self.siteURL = info[@"SiteURL"]; self.siteName = info[@"CFBundleDisplayName"];
    self.proxyHost = info[@"SiteProxyHost"]; self.proxyBase = info[@"SiteProxyBase"];
    self.injectJS = [NSString stringWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"inject" ofType:@"js"] encoding:NSUTF8StringEncoding error:nil];
    _held = [NSMutableDictionary new];

    Class cls = NSClassFromString(@"UIWebView");
    if (!cls) { [self fatal:@"На цій Apple TV немає рушія сторінок. Напишіть мені, яка версія tvOS."]; return; }
    self.web = (UIView<TVWeb> *)[[cls alloc] initWithFrame:self.view.bounds];
    self.web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [(id)self.web setValue:self forKey:@"delegate"];
    @try {
        [(id)self.web setValue:@YES forKey:@"scalesPageToFit"];
        [(id)self.web setValue:@YES forKey:@"allowsInlineMediaPlayback"];
        [(id)self.web setValue:@NO forKey:@"mediaPlaybackRequiresUserAction"];
    } @catch (NSException *e) {}
    self.web.backgroundColor = UIColor.blackColor;
    // без чорних полів: Apple TV за замовчуванням відсуває вміст від країв екрана
    UIScrollView *sv = self.web.scrollView;
    if (sv) { sv.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; sv.contentInset = UIEdgeInsetsZero; sv.scrollIndicatorInsets = UIEdgeInsetsZero; }
    self.web.insetsLayoutMarginsFromSafeArea = NO;
    self.web.userInteractionEnabled = NO;   // керуємо самі: курсор і пульт
    [self.view addSubview:self.web];

    self.cursor = [[UIImageView alloc] initWithImage:[self arrowImage]];
    self.cursor.layer.shadowColor = UIColor.blackColor.CGColor; self.cursor.layer.shadowOpacity = 0.6; self.cursor.layer.shadowRadius = 4;
    self.cursor.layer.shadowOffset = CGSizeMake(1, 2);
    [self.view addSubview:self.cursor];
    _c = CGPointMake(960, 540); [self drawCursor];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.color = UIColor.whiteColor; self.spinner.center = CGPointMake(1860, 60); self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];

    self.toastLabel = [UILabel new];
    self.toastLabel.font = [UIFont systemFontOfSize:30 weight:UIFontWeightMedium];
    self.toastLabel.textColor = UIColor.whiteColor; self.toastLabel.textAlignment = NSTextAlignmentCenter;
    self.toastLabel.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.92];
    self.toastLabel.layer.cornerRadius = 18; self.toastLabel.clipsToBounds = YES; self.toastLabel.alpha = 0;
    [self.view addSubview:self.toastLabel];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    pan.allowedTouchTypes = @[@(UITouchTypeIndirect)];
    pan.delegate = self;
    [self.view addGestureRecognizer:pan];
    UITapGestureRecognizer *sel = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(click)];
    sel.allowedPressTypes = @[@(UIPressTypeSelect)];
    [self.view addGestureRecognizer:sel];
    UITapGestureRecognizer *pp = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(showMenu)];
    pp.allowedPressTypes = @[@(UIPressTypePlayPause)];
    [self.view addGestureRecognizer:pp];

    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"testPage"]) {   // перевірка в симуляторі: сторінка з рекламою
        NSString *html = [NSString stringWithContentsOfURL:[[NSBundle mainBundle] URLForResource:@"test" withExtension:@"html"] encoding:NSUTF8StringEncoding error:nil];
        [self.web loadHTMLString:html baseURL:[NSURL URLWithString:@"https://liveball.sx/"]]; return;
    }
    NSString *start = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastURL"];
    if (!start.length || [start containsString:@"/.within.website/"]) start = self.siteURL;
    [self open:start];
}

- (void)fatal:(NSString *)msg {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds, 200, 300)];
    l.text = msg; l.numberOfLines = 0; l.textColor = UIColor.whiteColor; l.font = [UIFont systemFontOfSize:40];
    l.textAlignment = NSTextAlignmentCenter; [self.view addSubview:l];
}

- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }

#pragma mark - Адреси (Rezka через роутер)

/// Rezka ходить через роутер: там зберігається «пропуск» перевірки «не бот» і вхід в акаунт (спільний із Samsung).
- (NSURL *)viaProxy:(NSURL *)u {
    if (!self.proxyHost.length || !self.proxyBase.length) return u;
    NSString *h = u.host.lowercaseString;
    if (!([h isEqualToString:self.proxyHost] || [h isEqualToString:[@"www." stringByAppendingString:self.proxyHost]])) return u;
    NSURLComponents *c = [NSURLComponents componentsWithURL:u resolvingAgainstBaseURL:NO];
    NSString *rest = c.percentEncodedPath.length ? c.percentEncodedPath : @"/";
    if (c.percentEncodedQuery.length) rest = [rest stringByAppendingFormat:@"?%@", c.percentEncodedQuery];
    return [NSURL URLWithString:[self.proxyBase stringByAppendingString:rest.length ? rest : @"/"]];
}

- (void)open:(NSString *)s {
    NSURL *u = [NSURL URLWithString:s];
    if (!u) return;
    u = [self viaProxy:u];
    [self.web loadRequest:[NSURLRequest requestWithURL:u cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:self.proxyBase.length ? 20 : 40]];
}

#pragma mark - Рушій сторінок (делегат UIWebView)

- (BOOL)webView:(id)wv shouldStartLoadWithRequest:(NSURLRequest *)req navigationType:(NSInteger)type {
    NSURL *u = req.URL;
    if ([u.scheme isEqualToString:@"tvbridge"]) {
        NSString *arg = [u.query stringByRemovingPercentEncoding] ?: @"";
        if ([u.host isEqualToString:@"play"] && arg.length) [self playNative:arg];
        return NO;
    }
    if (![u.scheme hasPrefix:@"http"] && ![u.scheme isEqualToString:@"about"] && ![u.scheme isEqualToString:@"file"]) return NO;
    BOOL main = [req.mainDocumentURL isEqual:u];
    NSURL *p = [self viaProxy:u];
    if (main && ![p isEqual:u]) { [self.web loadRequest:[NSURLRequest requestWithURL:p]]; return NO; }
    // переходи на чужі сайти з реклами (переадресації) не пускаємо
    if (main && type != 0 && type != 1 && type != 3) {
        NSString *h = u.host.lowercaseString ?: @"";
        NSString *home = [NSURL URLWithString:self.siteURL].host;
        if (!([h containsString:@"rezka"] || [h containsString:@"liveball"] || [h hasPrefix:@"192.168."] || [h containsString:home ?: @"-"])) {
            [self toast:@"Перехід на інший сайт заблоковано"]; return NO;
        }
    }
    return YES;
}
- (void)webViewDidStartLoad:(id)wv { [self.spinner startAnimating]; _injectTicks = 0; }
- (void)webViewDidFinishLoad:(id)wv {
    [self.spinner stopAnimating];
    [self inject];
    NSString *cur = self.web.request.URL.absoluteString;
    if (cur.length && ![cur containsString:@"/.within.website/"] && ![cur hasPrefix:@"about:"]) {
        // зберігаємо справжню адресу сайту, а не адресу роутера
        if (self.proxyBase.length && [cur hasPrefix:self.proxyBase]) cur = [NSString stringWithFormat:@"https://%@%@", self.proxyHost, [cur substringFromIndex:self.proxyBase.length]];
        [[NSUserDefaults standardUserDefaults] setObject:cur forKey:@"lastURL"];
    }
    // сайти довантажують вміст після показу: ще кілька проходів чистки
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reinject) object:nil];
    [self performSelector:@selector(reinject) withObject:nil afterDelay:1.5];
}
- (void)webView:(id)wv didFailLoadWithError:(NSError *)e {
    [self.spinner stopAnimating];
    if (e.code == NSURLErrorCancelled || e.code == 102 || e.code == 204) return;
    if ([e.domain isEqualToString:NSURLErrorDomain] && (e.code == NSURLErrorCannotConnectToHost || e.code == NSURLErrorTimedOut) && self.proxyBase.length)
        [self toast:@"Роутер не відповідає. Перевірте, що Apple TV у домашньому Wi-Fi"];
    else [self toast:[NSString stringWithFormat:@"Не вдалося відкрити сторінку (%ld)", (long)e.code]];
}
- (void)inject {
    if (!self.injectJS) return;
    [self.web stringByEvaluatingJavaScriptFromString:self.injectJS];
    NSInteger z = [[NSUserDefaults standardUserDefaults] integerForKey:@"zoom"];
    if (z && z != 100) [self js:[NSString stringWithFormat:@"__tv.zoom(%ld)", (long)z]];
}
- (void)reinject { [self inject]; if (++_injectTicks < 6) [self performSelector:@selector(reinject) withObject:nil afterDelay:2]; }
- (NSString *)js:(NSString *)s { return [self.web stringByEvaluatingJavaScriptFromString:s] ?: @""; }

#pragma mark - Курсор

- (UIImage *)arrowImage {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(44, 56)];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(4, 3)]; [p addLineToPoint:CGPointMake(4, 45)]; [p addLineToPoint:CGPointMake(14.5, 35)];
        [p addLineToPoint:CGPointMake(22, 52)]; [p addLineToPoint:CGPointMake(29, 49)]; [p addLineToPoint:CGPointMake(21.5, 32.5)];
        [p addLineToPoint:CGPointMake(36, 32)]; [p closePath];
        [UIColor.whiteColor setFill]; [p fill];
        p.lineWidth = 2.5; p.lineJoinStyle = kCGLineJoinRound; [[UIColor colorWithWhite:0.08 alpha:1] setStroke]; [p stroke];
    }];
}
- (void)drawCursor {
    CGSize s = self.view.bounds.size;
    _c.x = MAX(0, MIN(s.width - 6, _c.x)); _c.y = MAX(0, MIN(s.height - 6, _c.y));
    self.cursor.frame = CGRectMake(_c.x - 4, _c.y - 3, 44, 56);
    NSTimeInterval now = CACurrentMediaTime();
    if (now - _lastHover > 0.12) {
        _lastHover = now;
        BOOL p = [[self js:[NSString stringWithFormat:@"window.__tv?__tv.hover(%f,%f):''", _c.x / s.width, _c.y / s.height]] isEqualToString:@"pointer"];
        if (p != _pointer) { _pointer = p; [UIView animateWithDuration:0.12 animations:^{ self.cursor.transform = p ? CGAffineTransformMakeScale(1.18, 1.18) : CGAffineTransformIdentity; }]; }
    }
}
- (CGFloat)speed { NSInteger v = [[NSUserDefaults standardUserDefaults] integerForKey:@"cursorSpeed"]; return v == 1 ? 0.65 : v == 3 ? 1.5 : 1.0; }

/// Рух курсора; біля верхнього й нижнього краю прокручуємо сторінку плавно.
- (void)moveBy:(CGPoint)d {
    CGSize s = self.view.bounds.size;
    CGFloat ny = _c.y + d.y;
    UIScrollView *sv = self.web.scrollView;
    if (ny > s.height - 24 && d.y > 0) { [self scrollBy:d.y * 1.4 in:sv]; ny = s.height - 24; }
    else if (ny < 24 && d.y < 0 && sv.contentOffset.y > 0) { [self scrollBy:d.y * 1.4 in:sv]; ny = 24; }
    _c = CGPointMake(_c.x + d.x, ny);
    [self drawCursor];
}
- (void)scrollBy:(CGFloat)dy in:(UIScrollView *)sv {
    if (!sv) { [self js:[NSString stringWithFormat:@"scrollBy(0,%f)", dy]]; return; }
    CGFloat max = MAX(0, sv.contentSize.height - sv.bounds.size.height);
    sv.contentOffset = CGPointMake(sv.contentOffset.x, MAX(0, MIN(max, sv.contentOffset.y + dy)));
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    CGPoint t = [g translationInView:self.view];
    if (g.state == UIGestureRecognizerStateBegan) _lastPan = CGPointZero;
    CGPoint d = CGPointMake(t.x - _lastPan.x, t.y - _lastPan.y); _lastPan = t;
    // повільний рух пальцем — точне наведення, швидкий — далеко; без різких стрибків
    CGFloat v = hypot(d.x, d.y), k = [self speed] * (v < 3 ? 0.22 : v < 10 ? 0.32 : v < 25 ? 0.45 : 0.6);
    d = CGPointMake(MAX(-60, MIN(60, d.x * k)), MAX(-60, MIN(60, d.y * k)));
    [self moveBy:d];
}

// Стрілки пульта: коротке натискання зсуває трохи, утримання плавно розганяє курсор.
- (void)holdStart:(UIPressType)t {
    _held[@(t)] = @(CACurrentMediaTime());
    [self stepFor:t by:12];
    if (!self.link) { self.link = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)]; [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; _last = 0; }
}
- (void)stepFor:(UIPressType)t by:(CGFloat)px {
    switch (t) {
        case UIPressTypeLeftArrow: [self moveBy:CGPointMake(-px, 0)]; break;
        case UIPressTypeRightArrow: [self moveBy:CGPointMake(px, 0)]; break;
        case UIPressTypeUpArrow: [self moveBy:CGPointMake(0, -px)]; break;
        case UIPressTypeDownArrow: [self moveBy:CGPointMake(0, px)]; break;
        default: break;
    }
}
- (void)frame:(CADisplayLink *)l {
    if (!_held.count) { [self.link invalidate]; self.link = nil; [self drawCursor]; return; }
    CFTimeInterval now = CACurrentMediaTime(), dt = _last ? MIN(0.05, now - _last) : 0.016; _last = now;
    for (NSNumber *k in _held.allKeys) {
        CFTimeInterval age = now - _held[k].doubleValue;
        if (age < 0.2) continue;
        CGFloat v = MIN(1300, 260 + (age - 0.2) * 1500) * [self speed];
        [self stepFor:(UIPressType)k.integerValue by:v * dt];
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)o { return YES; }

#pragma mark - Пульт

- (void)pressesBegan:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    UIPress *p = presses.anyObject;
    switch (p.type) {
        case UIPressTypeUpArrow: case UIPressTypeDownArrow: case UIPressTypeLeftArrow: case UIPressTypeRightArrow:
            [self holdStart:p.type]; return;
        case UIPressTypeSelect: case UIPressTypePlayPause: return;   // обробляють жести натискання
        case UIPressTypeMenu:
            if (self.web.canGoBack) { [self.web goBack]; return; }
            break;   // на першій сторінці — звичайний вихід на головний екран Apple TV
        default: break;
    }
    [super pressesBegan:presses withEvent:event];
}
- (void)pressesEnded:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    for (UIPress *p in presses) [_held removeObjectForKey:@(p.type)];
    UIPress *p = presses.anyObject;
    if (p.type == UIPressTypeMenu && !self.web.canGoBack) [super pressesEnded:presses withEvent:event];
}
- (void)pressesCancelled:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    for (UIPress *p in presses) [_held removeObjectForKey:@(p.type)];
    [super pressesCancelled:presses withEvent:event];
}

- (CGPoint)frac { CGSize s = self.view.bounds.size; return CGPointMake(_c.x / s.width, _c.y / s.height); }

- (void)click {
    [UIView animateWithDuration:0.08 animations:^{ self.cursor.transform = CGAffineTransformMakeScale(0.85, 0.85); }
                     completion:^(BOOL f) { [UIView animateWithDuration:0.1 animations:^{ self.cursor.transform = CGAffineTransformIdentity; }]; }];
    CGPoint f = [self frac];
    NSString *r = [self js:[NSString stringWithFormat:@"window.__tv?__tv.click(%f,%f):''", f.x, f.y]];
    if ([r isEqualToString:@"ok"]) {
        NSString *before = [self js:@"window.__tv?__tv.videos():'[]'"];
        for (NSNumber *delay in @[@1.5, @3.5, @7]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (self.presentedViewController) return;
                NSString *now = [self js:@"window.__tv?__tv.videos():'[]'"];
                if (now.length > 2 && ![now isEqualToString:before]) {
                    NSArray *l = [NSJSONSerialization JSONObjectWithData:[now dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
                    if (l.count) [self playNative:l.firstObject];
                }
            });
        }
    }
    if ([r hasPrefix:@"frame:"]) { [self toast:@"Відкриваю плеєр на весь екран"]; [self open:[r substringFromIndex:6]]; }
    else if ([r hasPrefix:@"input:"]) {
        NSString *rest = [r substringFromIndex:6];
        NSRange nl = [rest rangeOfString:@"\n"];
        NSString *val = nl.location == NSNotFound ? rest : [rest substringToIndex:nl.location];
        NSString *hint = nl.location == NSNotFound ? @"" : [rest substringFromIndex:nl.location + 1];
        [self askText:val hint:hint];
    }
}

- (void)askText:(NSString *)val hint:(NSString *)hint {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:hint.length ? hint : @"Введіть текст" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = val; tf.placeholder = hint; }];
    __weak typeof(self) w = self;
    NSString *(^esc)(NSString *) = ^NSString *(NSString *s) {
        NSData *d = [NSJSONSerialization dataWithJSONObject:@[s ?: @""] options:0 error:nil];
        NSString *j = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        return [j substringWithRange:NSMakeRange(1, j.length - 2)];
    };
    [a addAction:[UIAlertAction actionWithTitle:@"Знайти / відправити" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [w js:[NSString stringWithFormat:@"__tv.type(%@,true)", esc(a.textFields.firstObject.text)]]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Лише вписати" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [w js:[NSString stringWithFormat:@"__tv.type(%@,false)", esc(a.textFields.firstObject.text)]]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Скасувати" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

#pragma mark - Відео в плеєрі Apple TV

- (void)playNative:(NSString *)url {
    NSURL *u = [NSURL URLWithString:url];
    static NSString *lastURL; static NSTimeInterval lastAt;
    if (!u || self.presentedViewController) return;
    if ([url isEqualToString:lastURL] && CACurrentMediaTime() - lastAt < 4) return;
    lastURL = url; lastAt = CACurrentMediaTime();
    NSString *ref = self.web.request.URL.absoluteString ?: self.siteURL;
    NSDictionary *hdr = @{ @"Referer": ref, @"User-Agent": [[NSUserDefaults standardUserDefaults] stringForKey:@"UserAgent"] ?: @"" };
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:u options:@{ @"AVURLAssetHTTPHeaderFieldsKey": hdr }];
    AVPlayerViewController *pc = [AVPlayerViewController new];
    pc.player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:asset]];
    [self presentViewController:pc animated:YES completion:^{ [pc.player play]; }];
}
- (void)chooseVideo {
    NSData *d = [[self js:@"window.__tv?__tv.videos():'[]'"] dataUsingEncoding:NSUTF8StringEncoding];
    NSArray *list = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    if (!list.count) { [self toast:@"Відео на сторінці не знайдено. Спершу натисніть Play у плеєрі сайту"]; return; }
    if (list.count == 1) { [self playNative:list[0]]; return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Яке відео відкрити?" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [list enumerateObjectsUsingBlock:^(NSString *u, NSUInteger i, BOOL *stop) {
        NSString *name = [NSString stringWithFormat:@"Відео %lu (%@)", (unsigned long)i + 1, [NSURL URLWithString:u].host ?: @""];
        [a addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self playNative:u]; }]];
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Скасувати" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

#pragma mark - Меню (Play/Pause)

- (void)showMenu {
    if (self.presentedViewController) return;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSInteger z = [ud integerForKey:@"zoom"] ?: 100, sp = [ud integerForKey:@"cursorSpeed"] ?: 2;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:self.siteName message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) w = self;
    void (^add)(NSString *, void (^)(void)) = ^(NSString *t, void (^b)(void)) {
        [a addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { b(); }]];
    };
    add(@"Відкрити відео в плеєрі Apple TV", ^{ [w chooseVideo]; });
    add(@"Оновити сторінку", ^{ [w.web reload]; });
    add(@"Головна сторінка сайту", ^{ [w open:w.siteURL]; });
    add(@"Сховати рекламу під курсором", ^{ CGPoint f = [w frac]; NSString *r = [w js:[NSString stringWithFormat:@"__tv.hide(%f,%f)", f.x, f.y]]; [w toast:r.length ? @"Сховано. Браузер запам'ятав це" : @"Тут нема що ховати"]; });
    add(@"Показати все сховане", ^{ [w js:@"__tv.unhide()"]; [w.web reload]; });
    add([NSString stringWithFormat:@"Масштаб сторінки: %ld%%", (long)z], ^{ NSInteger nz = z >= 150 ? 75 : z + 25; [ud setInteger:nz forKey:@"zoom"]; [w js:[NSString stringWithFormat:@"__tv.zoom(%ld)", (long)nz]]; [w toast:[NSString stringWithFormat:@"Масштаб %ld%%", (long)nz]]; });
    add([NSString stringWithFormat:@"Швидкість курсора: %@", sp == 1 ? @"повільна" : sp == 3 ? @"швидка" : @"звичайна"], ^{ [ud setInteger:sp % 3 + 1 forKey:@"cursorSpeed"]; });
    add([NSString stringWithFormat:@"Блокування реклами: %@ (заблоковано %ld)", AdBlockProtocol.enabled ? @"УВІМК." : @"ВИМК.", (long)AdBlockProtocol.blockedCount], ^{ [AdBlockProtocol setEnabled:!AdBlockProtocol.enabled]; [w.web reload]; });
    add(@"Очистити кеш", ^{ [w clearCache]; });
    [a addAction:[UIAlertAction actionWithTitle:@"Закрити меню" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

/// Чистить лише дані цього застосунку: кеш сторінок і картинок. Вхід у Rezka живе на роутері й не зникає.
- (void)clearCache {
    [[NSURLCache sharedURLCache] removeAllCachedResponses];
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *f in [fm contentsOfDirectoryAtPath:caches error:nil])
        if (![f containsString:@"LocalStorage"]) [fm removeItemAtPath:[caches stringByAppendingPathComponent:f] error:nil];
    [self toast:@"Кеш очищено"];
    [self.web reload];
}

#pragma mark - Повідомлення

- (void)toast:(NSString *)t {
    self.toastLabel.text = [NSString stringWithFormat:@"   %@   ", t];
    [self.toastLabel sizeToFit];
    CGRect r = self.toastLabel.frame; r.size.height = 72; r.size.width += 40;
    r.origin = CGPointMake((self.view.bounds.size.width - r.size.width) / 2, self.view.bounds.size.height - 150);
    self.toastLabel.frame = r;
    [UIView animateWithDuration:0.2 animations:^{ self.toastLabel.alpha = 1; }];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideToast) object:nil];
    [self performSelector:@selector(hideToast) withObject:nil afterDelay:3.2];
}
- (void)hideToast { [UIView animateWithDuration:0.3 animations:^{ self.toastLabel.alpha = 0; }]; }
@end
