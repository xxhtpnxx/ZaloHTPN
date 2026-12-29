// Bản dò: mô tả cấu trúc màn hình Zalo đang mở. Chỉ ghi tên class, tên trường, kiểu và hình dạng dữ liệu
// (ví dụ "chuỗi 19 chữ số"), không ghi giá trị. Không hook và không thay đổi gì trong Zalo.
#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import <malloc/malloc.h>
#import <objc/runtime.h>

@interface ZPWindow : UIWindow
@end

static BOOL Match(NSString *s, NSString *pattern) {
    return [s rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

#pragma mark - Đọc đối tượng an toàn

/// Con trỏ có đúng là một đối tượng còn sống không. Trường kiểu assign có thể trỏ vào vùng đã giải phóng,
/// đụng vào sẽ văng app, nên kiểm tra vùng nhớ và class trước khi dùng.
static BOOL Alive(const void *ptr) {
    static NSMutableSet<NSNumber *> *classes;
    if (!ptr) return NO;
    if ((uintptr_t)ptr >> 63) return YES; // tagged pointer: số hoặc chuỗi ngắn nằm ngay trong con trỏ
    if ((uintptr_t)ptr & 7) return NO;
    uintptr_t isa = 0;
    vm_size_t got = 0;
    if (vm_read_overwrite(mach_task_self(), (vm_address_t)ptr, sizeof isa, (vm_address_t)&isa, &got) != KERN_SUCCESS) return NO;
    if (!classes) {
        classes = [NSMutableSet set];
        unsigned n = 0;
        Class *list = objc_copyClassList(&n);
        for (unsigned i = 0; i < n; i++) [classes addObject:@((uintptr_t)(__bridge void *)list[i])];
        free(list);
    }
    uintptr_t cls = isa & 0x0000000ffffffff8ULL;
    if (![classes containsObject:@(cls)]) return NO;
    return malloc_size(ptr) >= class_getInstanceSize((__bridge Class)(void *)cls);
}

/// Mô tả hình dạng của giá trị, không lộ nội dung.
static NSString *Shape(id v) {
    if (!v) return @"nil";
    if ([v isKindOfClass:NSString.class]) {
        NSString *s = v;
        NSString *kind = !s.length ? @"rỗng" : Match(s, @"^[0-9]+$") ? @"toàn số" : Match(s, @"^https?://") ? @"link" :
                         Match(s, @"^[0-9A-Za-z_-]+$") ? @"chữ và số" : @"chữ";
        return [NSString stringWithFormat:@"chuỗi %@ (%lu)", kind, (unsigned long)s.length];
    }
    if ([v isKindOfClass:NSNumber.class]) return [NSString stringWithFormat:@"số (%lu chữ số)", (unsigned long)[v stringValue].length];
    if ([v isKindOfClass:NSArray.class] || [v isKindOfClass:NSDictionary.class] || [v isKindOfClass:NSSet.class]) {
        NSUInteger n = [v count];
        id first = [v isKindOfClass:NSArray.class] && n ? [v firstObject] : nil;
        return [NSString stringWithFormat:@"%@ x%lu%@", NSStringFromClass([v class]), (unsigned long)n,
                first ? [@" của " stringByAppendingString:NSStringFromClass([first class])] : @""];
    }
    return NSStringFromClass([v class]);
}

static NSString *const kInteresting = @"chat|conver|thread|user|friend|peer|profile|contact|model|info|uid|group|avatar|title|name|session|receiver|partner|target|param|state|header|navi";

/// Class của app (không phải của hệ thống).
static BOOL IsAppClass(Class c) {
    const char *image = class_getImageName(c);
    return image && strstr(image, ".app/");
}

static void Describe(id obj, int depth, NSString *indent, NSMutableSet *seen, NSMutableString *out) {
    if (out.length > 60000) return;
    for (Class c = object_getClass(obj); c && IsAppClass(c); c = class_getSuperclass(c)) {
        [out appendFormat:@"%@[%@]\n", indent, NSStringFromClass(c)];
        unsigned n = 0;
        Ivar *list = class_copyIvarList(c, &n);
        for (unsigned i = 0; i < n && i < 120; i++) {
            NSString *name = @(ivar_getName(list[i]) ?: "?"), *type = @(ivar_getTypeEncoding(list[i]) ?: "");
            if (type.length > 60) type = [[type substringToIndex:60] stringByAppendingString:@"…"];
            NSString *extra = @"";
            id value = nil;
            if ([type hasPrefix:@"@"] && ![type hasPrefix:@"@?"] && Match([name stringByAppendingString:type], kInteresting)) {
                const void *raw = *(const void **)((const char *)(__bridge const void *)obj + ivar_getOffset(list[i]));
                if (Alive(raw)) {
                    value = (__bridge id)raw;
                    extra = [@" = " stringByAppendingString:Shape(value)];
                } else extra = raw ? @" = (không đọc)" : @" = nil";
            }
            [out appendFormat:@"%@  %@ %@%@\n", indent, name, type.length ? type : @"(Swift)", extra];
            if (value && depth > 0 && IsAppClass([value class]) && ![value isKindOfClass:UIView.class] && ![value isKindOfClass:UIViewController.class] &&
                ![seen containsObject:NSStringFromClass([value class])]) {
                [seen addObject:NSStringFromClass([value class])];
                Describe(value, depth - 1, [indent stringByAppendingString:@"    "], seen, out);
            }
        }
        free(list);
    }
}

#pragma mark - Màn hình

static void Controllers(UIViewController *vc, NSMutableArray *out, int depth) {
    if (!vc || depth > 20) return;
    if (vc.viewIfLoaded.window && !vc.view.hidden) [out addObject:vc];
    for (UIViewController *child in vc.childViewControllers) Controllers(child, out, depth + 1);
    if (vc.presentedViewController.presentingViewController == vc) Controllers(vc.presentedViewController, out, depth + 1);
}

static NSString *TextOf(UIView *v) {
    for (NSString *name in @[@"text", @"attributedText"]) {
        SEL sel = NSSelectorFromString(name);
        NSMethodSignature *sig = [v respondsToSelector:sel] ? [v methodSignatureForSelector:sel] : nil;
        if (!sig || sig.numberOfArguments != 2 || sig.methodReturnType[0] != '@') continue;
        id value = ((id (*)(id, SEL))[v methodForSelector:sel])(v, sel);
        if ([value isKindOfClass:NSAttributedString.class]) value = [value string];
        if ([value isKindOfClass:NSString.class] && [value length]) return value;
    }
    return v.accessibilityLabel;
}

/// Các view có chữ hoặc ảnh trong vùng thanh tiêu đề, kèm vị trí.
static void Header(UIView *v, UIWindow *w, CGFloat bottom, NSMutableString *out, int *budget) {
    if (v.hidden || v.alpha < 0.05 || --*budget < 0 || [v isKindOfClass:UIScrollView.class]) return;
    CGRect r = [v convertRect:v.bounds toView:w];
    if (CGRectGetMinY(r) > bottom) return;
    NSString *text = TextOf(v);
    BOOL image = [v isKindOfClass:UIImageView.class] || v.layer.contents;
    if ((text.length || image) && CGRectGetMaxY(r) <= bottom + 6)
        [out appendFormat:@"  %@ (%.0f,%.0f %.0fx%.0f)%@%@\n", NSStringFromClass(v.class), r.origin.x, r.origin.y, r.size.width, r.size.height,
            text.length ? [NSString stringWithFormat:@" chữ %lu", (unsigned long)text.length] : @"", image ? @" ảnh" : @""];
    for (UIView *sub in v.subviews) Header(sub, w, bottom, out, budget);
}

static void Texts(UIView *v, UIView *list, NSCountedSet *out, int *budget) {
    if (v.hidden || --*budget < 0) return;
    NSString *text = TextOf(v);
    if (text.length) {
        CGRect r = [v convertRect:v.bounds toView:list.superview];
        CGFloat left = CGRectGetMinX(r) - CGRectGetMinX(list.frame), right = CGRectGetMaxX(list.frame) - CGRectGetMaxX(r);
        BOOL phone = Match(text, @"(?<![0-9])(\\+?84|0)[ .-]?[235789]([ .-]?[0-9]){8,9}(?![0-9])");
        [out addObject:[NSString stringWithFormat:@"%@ %@%@", NSStringFromClass(v.class),
                        r.size.width > list.bounds.size.width * 0.85 ? @"rộng" : left < right ? @"trái" : @"phải", phone ? @" có SĐT" : @""]];
    }
    for (UIView *sub in v.subviews) Texts(sub, list, out, budget);
}

static void Lists(UIView *root, NSMutableString *out) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 1500; i++) {
        UIView *v = queue[i];
        if (v.hidden) continue;
        if ([v isKindOfClass:UIScrollView.class] && v.bounds.size.height > 250) {
            UIScrollView *s = (UIScrollView *)v;
            [out appendFormat:@"Danh sách: %@%@, delegate %@\n", NSStringFromClass(v.class), v.transform.d < 0 ? @" (lật)" : @"", NSStringFromClass([(id)s.delegate class])];
            NSCountedSet *rows = [NSCountedSet set], *texts = [NSCountedSet set];
            int budget = 3000;
            for (UIView *row in v.subviews) {
                if (!CGRectIntersectsRect(row.frame, s.bounds)) continue;
                [rows addObject:NSStringFromClass(row.class)];
                Texts(row, v, texts, &budget);
            }
            for (NSString *r in rows) [out appendFormat:@"  dòng %@ x%lu\n", r, (unsigned long)[rows countForObject:r]];
            for (NSString *t in texts) [out appendFormat:@"  chữ %@ x%lu\n", t, (unsigned long)[texts countForObject:t]];
        }
        [queue addObjectsFromArray:v.subviews];
    }
}

/// Class và phương thức có vẻ dùng để mở cuộc trò chuyện.
static void Openers(NSMutableString *out) {
    unsigned n = 0;
    int shown = 0;
    Class *list = objc_copyClassList(&n);
    [out appendString:@"\nPhương thức có thể mở chat:\n"];
    for (unsigned i = 0; i < n && shown < 250; i++) {
        if (!IsAppClass(list[i])) continue;
        NSString *name = @(class_getName(list[i]));
        if (!Match(name, @"router|navigat|coordinator|delegate$|deeplink|url|chat.*(manager|helper|util|service)|main.*controller")) continue;
        for (Class c in @[list[i], object_getClass(list[i])]) {
            unsigned m = 0;
            Method *methods = class_copyMethodList(c, &m);
            for (unsigned k = 0; k < m && shown < 250; k++) {
                NSString *sel = NSStringFromSelector(method_getName(methods[k]));
                if (!Match(sel, @"(open|show|go|push|present|navigate|start|handle).*(chat|conver|url|link)")) continue;
                [out appendFormat:@"  %@[%@ %@]\n", class_isMetaClass(c) ? @"+" : @"-", name, sel];
                shown++;
            }
            free(methods);
        }
    }
    free(list);
}

static NSString *Report(UIWindowScene *scene) {
    NSMutableString *s = [NSMutableString string];
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    [s appendFormat:@"ZaloHTPN " HT_VERSION @"\nZalo %@\niOS %@\nApp delegate: %@\nScene delegate: %@\n", info[@"CFBundleShortVersionString"],
        UIDevice.currentDevice.systemVersion, NSStringFromClass([(id)UIApplication.sharedApplication.delegate class]), NSStringFromClass([(id)scene.delegate class])];
    NSMutableArray *schemes = [NSMutableArray array];
    for (NSDictionary *t in info[@"CFBundleURLTypes"]) [schemes addObjectsFromArray:t[@"CFBundleURLSchemes"] ?: @[]];
    [s appendFormat:@"Scheme: %@\n\nMàn hình đang hiện:\n", [schemes componentsJoinedByString:@", "]];

    NSMutableArray<UIViewController *> *all = [NSMutableArray array];
    for (UIWindow *w in scene.windows) if (!w.hidden && ![w isKindOfClass:ZPWindow.class]) Controllers(w.rootViewController, all, 0);
    for (UIViewController *vc in all) [s appendFormat:@"- %@%@\n", NSStringFromClass(vc.class), vc.title.length || vc.navigationItem.title.length ? @" (có tiêu đề)" : @""];

    UIWindow *main = all.firstObject.view.window;
    if (main) {
        int budget = 2000;
        [s appendString:@"\nThanh tiêu đề:\n"];
        Header(main, main, main.safeAreaInsets.top + 60, s, &budget);
        [s appendString:@"\n"];
        Lists(main, s);
    }
    NSMutableSet *seen = [NSMutableSet set];
    for (UIViewController *vc in all.reverseObjectEnumerator) {
        if (!IsAppClass(vc.class) || [vc isKindOfClass:UINavigationController.class] || [vc isKindOfClass:UITabBarController.class]) continue;
        [s appendFormat:@"\n== %@\n", NSStringFromClass(vc.class)];
        Describe(vc, 2, @"", seen, s);
    }
    Openers(s);
    return s;
}

#pragma mark - Nút nổi

@interface ZPRoot : UIViewController
@end

@implementation ZPRoot {
    UIButton *_button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIButtonConfiguration *cfg = UIButtonConfiguration.filledButtonConfiguration;
    cfg.image = [UIImage systemImageNamed:@"stethoscope"];
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:16];
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsZero;
    cfg.baseBackgroundColor = UIColor.systemOrangeColor;
    _button = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
    _button.accessibilityLabel = @"Dò cấu trúc màn hình";
    _button.frame = CGRectMake(self.view.bounds.size.width - 56, self.view.bounds.size.height * 0.45, 44, 44);
    [_button addTarget:self action:@selector(probe) forControlEvents:UIControlEventTouchUpInside];
    [_button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [self.view addSubview:_button];
}

- (void)drag:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.view];
    [pan setTranslation:CGPointZero inView:self.view];
    CGRect area = CGRectInset(UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets), 24, 24);
    _button.center = CGPointMake(MIN(MAX(_button.center.x + t.x, CGRectGetMinX(area)), CGRectGetMaxX(area)),
                                 MIN(MAX(_button.center.y + t.y, CGRectGetMinY(area)), CGRectGetMaxY(area)));
}

- (void)probe {
    NSString *report = Report(self.view.window.windowScene);
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Đã dò xong"
        message:@"Nội dung chỉ có tên class và tên trường, không có tên khách, SĐT hay tin nhắn." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Gửi thành file" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSURL *url = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"ZaloHTPN-do.txt"];
        if (![report writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]) return;
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
        share.popoverPresentationController.sourceView = self->_button;
        [self presentViewController:share animated:YES completion:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Copy" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { UIPasteboard.generalPasteboard.string = report; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

@end

@implementation ZPWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    UIViewController *root = self.rootViewController;
    if (root.presentedViewController) return hit;
    return [hit isDescendantOfView:root.view] && hit != root.view ? hit : nil;
}
- (BOOL)canBecomeKeyWindow { return self.rootViewController.presentedViewController != nil; }
- (BOOL)_canAffectStatusBarAppearance { return NO; } // để Zalo tự quyết định thanh trạng thái
@end

static ZPWindow *gWindow;

/// Chạy mỗi giây: tạo nút nếu chưa có, và đưa nút lên lại nếu bị Zalo ẩn, che hoặc đổi scene.
static void Ensure(void) {
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        if (!scene || s.activationState == UISceneActivationStateForegroundActive) scene = (UIWindowScene *)s;
    }
    if (!scene) return;
    BOOL first = !gWindow;
    if (first) {
        gWindow = [[ZPWindow alloc] initWithWindowScene:scene];
        gWindow.frame = scene.coordinateSpace.bounds;
        gWindow.windowLevel = UIWindowLevelAlert + 100;
        gWindow.rootViewController = [ZPRoot new];
    }
    if (gWindow.windowScene != scene && !gWindow.rootViewController.presentedViewController) gWindow.windowScene = scene;
    if (gWindow.hidden) gWindow.hidden = NO;
    if (!first) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"ZaloHTPN đã chạy" message:@"Nút dò màu cam nằm ở mép phải màn hình."
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [gWindow.rootViewController presentViewController:a animated:YES completion:nil];
}

__attribute__((constructor)) static void Init(void) {
    NSLog(@"[ZaloHTPN] loaded " HT_VERSION @" in %@", NSBundle.mainBundle.bundleIdentifier);
    if ([NSBundle.mainBundle.bundlePath hasSuffix:@".appex"]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        Ensure();
        [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { Ensure(); }];
    });
}
