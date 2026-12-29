// Nhận diện đoạn chat đang mở mà không hook Zalo. Cấu trúc lấy từ bản dò trên Zalo 26.12.01:
//   BaseChatTVC (cha của ChatTableViewController)
//     _conversationModel._threadId, _toUserID : mã người hoặc nhóm
//     _displayName                            : tên đang hiện
//     _profileEntity.avatarurl, .mobile       : ảnh đại diện, SĐT trong hồ sơ
// Không đọc được trường nào thì trả về rỗng.
#import "HTHistory.h"
#import "HTPhoneScan.h"
#import "HTParser.h"
#import "HTUI.h"
#import <QuartzCore/QuartzCore.h>
#import <mach/mach.h>
#import <malloc/malloc.h>
#import <objc/runtime.h>

static BOOL HTMatch(NSString *s, NSString *pattern) {
    return [s rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

#pragma mark - Đọc đối tượng

/// Con trỏ có đúng là đối tượng còn sống không. Trường kiểu assign có thể trỏ vào vùng đã giải phóng.
static BOOL HTAlive(const void *ptr) {
    if (!ptr) return NO;
    if ((uintptr_t)ptr >> 63) return YES; // tagged pointer
    if ((uintptr_t)ptr & 7) return NO;
    uintptr_t isa = 0;
    vm_size_t got = 0;
    if (vm_read_overwrite(mach_task_self(), (vm_address_t)ptr, sizeof isa, (vm_address_t)&isa, &got) != KERN_SUCCESS) return NO;
    static NSMutableSet<NSNumber *> *classes;
    static int known;
    static CFTimeInterval checked;
    CFTimeInterval now = CACurrentMediaTime();
    // Class mới có thể được nạp thêm khi app chạy; kiểm tra lại nhiều nhất 5 giây một lần.
    BOOL stale = !classes || (now - checked > 5 && objc_getClassList(NULL, 0) != known);
    if (!classes || now - checked > 5) checked = now;
    if (stale) {
        known = objc_getClassList(NULL, 0);
        classes = [NSMutableSet set];
        unsigned n = 0;
        Class *list = objc_copyClassList(&n);
        for (unsigned i = 0; i < n; i++) [classes addObject:@((uintptr_t)(__bridge void *)list[i])];
        free(list);
    }
    uintptr_t cls = isa & 0x0000000ffffffff8ULL;
    if (![classes containsObject:@(cls)]) return NO;
    size_t size = malloc_size(ptr);
    return size >= class_getInstanceSize((__bridge Class)(void *)cls) || (!size && (__bridge Class)(void *)cls == object_getClass(@"hằng"));
}

/// Giá trị một ivar kiểu đối tượng, nil nếu không có hoặc không an toàn.
static id HTField(id obj, NSString *name) {
    if (!obj) return nil;
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name.UTF8String);
    const char *type = iv ? ivar_getTypeEncoding(iv) : NULL;
    if (!type || type[0] != '@' || type[1] == '?') return nil;
    const void *raw = *(const void **)((const char *)(__bridge const void *)obj + ivar_getOffset(iv));
    return HTAlive(raw) ? (__bridge id)raw : nil;
}

/// Gọi getter không tham số trả về đối tượng.
static id HTGet(id obj, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!obj || ![obj respondsToSelector:sel]) return nil;
    NSMethodSignature *sig = [obj methodSignatureForSelector:sel];
    if (sig.numberOfArguments != 2 || sig.methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))[obj methodForSelector:sel])(obj, sel);
}

static NSString *HTString(id obj, NSArray<NSString *> *fields) {
    for (NSString *f in fields) {
        id v = HTField(obj, f) ?: HTGet(obj, [f hasPrefix:@"_"] ? [f substringFromIndex:1] : f);
        if ([v isKindOfClass:NSString.class] && [v length]) return [v copy];
    }
    return nil;
}

#pragma mark - Tìm màn hình chat

static void HTCollectControllers(UIViewController *vc, NSMutableArray *out, int depth) {
    if (!vc || depth > 20) return;
    if (vc.viewIfLoaded.window && !vc.view.hidden) [out addObject:vc];
    for (UIViewController *child in vc.childViewControllers) HTCollectControllers(child, out, depth + 1);
    if (vc.presentedViewController.presentingViewController == vc) HTCollectControllers(vc.presentedViewController, out, depth + 1);
}

static NSArray<UIViewController *> *HTVisibleControllers(UIWindowScene *scene) {
    NSMutableArray *out = [NSMutableArray array];
    for (UIWindow *w in scene.windows)
        if (!w.hidden && ![w isKindOfClass:HTOverlayWindow.class]) HTCollectControllers(w.rootViewController, out, 0);
    return out;
}

static UIViewController *HTChatController(UIWindowScene *scene) {
    Class base = NSClassFromString(@"BaseChatTVC") ?: NSClassFromString(@"ChatTableViewController");
    if (!base) return nil;
    for (UIViewController *vc in HTVisibleControllers(scene).reverseObjectEnumerator)
        if ([vc isKindOfClass:base]) return vc;
    return nil;
}

#pragma mark - Ảnh đại diện

static NSMutableDictionary<NSString *, NSMutableArray *> *gWaiting; // link đang tải -> các block chờ

static NSCache<NSString *, UIImage *> *HTAvatars(void) {
    static NSCache *c;
    if (!c) { c = [NSCache new]; c.countLimit = 50; }
    return c;
}

static void HTFetchAvatar(NSString *link, void (^block)(UIImage *)) {
    UIImage *hit = [HTAvatars() objectForKey:link];
    if (hit) { if (block) block(hit); return; }
    if (!gWaiting) gWaiting = [NSMutableDictionary dictionary];
    NSMutableArray *waiting = gWaiting[link];
    if (waiting) { if (block) [waiting addObject:[block copy]]; return; }
    NSURL *url = [NSURL URLWithString:link];
    if (!url.host.length || !([url.scheme isEqualToString:@"https"] || [url.scheme isEqualToString:@"http"])) return;
    gWaiting[link] = waiting = [NSMutableArray array];
    if (block) [waiting addObject:[block copy]];
    static NSURLSession *session;
    if (!session) session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    [[session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        BOOL ok = [(NSHTTPURLResponse *)response statusCode] == 200 && data.length < 8 * 1024 * 1024;
        UIImage *image = ok ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *blocks = gWaiting[link];
            if (image) {
                [gWaiting removeObjectForKey:link];
                [HTAvatars() setObject:image forKey:link];
                for (void (^b)(UIImage *) in blocks) b(image);
            } else {
                // Giữ dấu "đang chờ" 30 giây để không gọi lại liên tục khi mạng lỗi.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [gWaiting removeObjectForKey:link]; });
            }
        });
    }] resume];
}

#pragma mark -

@implementation HTThread {
    NSString *_avatarLink;
}

- (BOOL)isGroup { return [self.link hasPrefix:@"2:"]; }
- (NSArray<NSString *> *)ids { return self.link.length > 2 ? @[[self.link substringFromIndex:2]] : @[]; }

+ (UIViewController *)chatControllerInScene:(UIWindowScene *)scene { return HTChatController(scene); }

+ (instancetype)currentInScene:(UIWindowScene *)scene {
    UIViewController *vc = HTChatController(scene);
    if (!vc) return nil;
    HTThread *t = [HTThread new];
    id model = HTField(vc, @"_conversationModel");
    NSString *rowID = HTString(model, @[@"_threadId"]) ?: HTString(vc, @[@"_toUserID"]);
    if (rowID && HTMatch(rowID, @"^[a-z]{0,6}_?[0-9]{4,}$")) {
        BOOL group = HTMatch(NSStringFromClass(vc.class), @"group") || HTMatch(NSStringFromClass([model class]), @"group");
        t.key = [@"zalo:" stringByAppendingString:rowID];
        t.link = [NSString stringWithFormat:@"%d:%@", group ? 2 : 1, rowID];
    } else {
        t.key = t.link = @"";
    }
    t.myID = HTString(model, @[@"_ownerId"]);
    id profile = HTField(vc, @"_profileEntity");
    NSString *title = HTString(vc, @[@"_displayName", @"_titleString"]) ?: vc.title ?: vc.navigationItem.title ?: HTString(profile, @[@"displayname"]);
    t.title = [title ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // Hồ sơ phải đúng là của người đang chat, vì Zalo có thể nạp hồ sơ chậm hơn màn hình.
    BOOL sameUser = !t.isGroup && rowID && [HTString(profile, @[@"userid"]) isEqualToString:rowID];
    if (sameUser) t.profilePhone = HTFindPhones(HTString(profile, @[@"mobile"]) ?: @"").firstObject;
    if (sameUser || t.isGroup) {
        id group = nil;
        if (t.isGroup) for (NSString *f in @[@"_groupEntity", @"_groupInfo", @"_groupInfoEntity", @"_profileEntity"]) if ((group = HTField(vc, f))) break;
        NSString *link = HTString(t.isGroup ? group : profile, @[@"_avatarurlfull", @"avatarurl", @"_avatarurl", @"_avatar", @"avatar"]);
        if (link && HTMatch(link, @"^https?://")) {
            t->_avatarLink = link; // chỉ tải khi bấm nút
        }
    }
    return t.key.length || t.title.length ? t : nil;
}

- (void)loadAvatarInScene:(UIWindowScene *)scene {
    if (!_avatarLink) { self.avatar = nil; return; }
    HTFetchAvatar(_avatarLink, nil); // chưa có thì bắt đầu tải
    self.avatar = [HTAvatars() objectForKey:_avatarLink];
}

- (void)whenAvatarReady:(void (^)(UIImage *))block { if (_avatarLink) HTFetchAvatar(_avatarLink, block); }

+ (NSString *)messageInCell:(UIView *)cell sender:(NSString **)sender {
    Class chat = NSClassFromString(@"ChatEntity");
    if (!chat) return nil;
    for (NSString *a in @[@"object", @"item", @"tableItem", @"talkItem"]) {
        id item = HTGet(cell, a) ?: HTField(cell, [@"_" stringByAppendingString:a]);
        if (!item) continue;
        id entity = [item isKindOfClass:chat] ? item : nil;
        for (NSString *b in @[@"chatEntity", @"chat", @"entity", @"message", @"talk"]) {
            if (entity) break;
            id v = HTField(item, [@"_" stringByAppendingString:b]) ?: HTField(item, b) ?: HTGet(item, b);
            if ([v isKindOfClass:chat]) entity = v;
        }
        if (!entity) continue;
        if (sender) *sender = HTString(entity, @[@"fuid"]);
        return HTString(entity, @[@"message"]);
    }
    return nil;
}

+ (NSString *)diagnosticsInScene:(UIWindowScene *)scene {
    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"ZaloHTPN " HT_VERSION @"\nZalo %@\niOS %@\n\nMàn hình đang hiện:\n",
        NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"], UIDevice.currentDevice.systemVersion];
    for (UIViewController *vc in HTVisibleControllers(scene)) [s appendFormat:@"- %@\n", NSStringFromClass(vc.class)];
    HTThread *t = [self currentInScene:scene];
    [t loadAvatarInScene:scene];
    [s appendFormat:@"\nMã chat: %@\nTên chat: %@\nLoại: %@\n", t.key.length ? @"đọc được" : @"KHÔNG", t.title.length ? @"đọc được" : @"KHÔNG",
        !t.link.length ? @"?" : t.isGroup ? @"nhóm" : @"cá nhân"];
    [s appendFormat:@"Link ảnh: %@, ảnh: %@\nSĐT hồ sơ: %@\nLần mở chat gần nhất: %@\n", t && t->_avatarLink ? @"có" : @"KHÔNG",
        t.avatar ? [NSString stringWithFormat:@"%.0f px", t.avatar.size.width * t.avatar.scale] : @"KHÔNG", t.profilePhone ? @"có" : @"không", HTOpenChatLog()];
    if (t) [s appendString:[HTPhoneScan diagnosticsInScene:scene]];
    [s appendFormat:@"Kho tin nhắn: %@\n", [HTHistory log]];
    UIViewController *vc = HTChatController(scene);
    for (Class c = vc.class; c && c != UIViewController.class; c = class_getSuperclass(c)) {
        unsigned n = 0;
        Ivar *list = class_copyIvarList(c, &n);
        [s appendFormat:@"\n[%@]\n", NSStringFromClass(c)];
        for (unsigned i = 0; i < n; i++) {
            NSString *name = @(ivar_getName(list[i]) ?: "");
            if (HTMatch(name, @"group|user|entity|avatar|thread|name|model")) [s appendFormat:@"  %@ %s\n", name, ivar_getTypeEncoding(list[i])];
        }
        free(list);
    }
    return s;
}

@end
