#import "HTUI.h"
#import "HTIsland.h"
#import "HTParser.h"
#import "HTShare.h"
#import "HTPhoneScan.h"
#import <LocalAuthentication/LocalAuthentication.h>

static const CGFloat kSize = 32;
// Vị trí kéo tay, nhớ riêng cho hộp thư và cho màn hình chat (tỉ lệ 0…1 của vùng cho phép).
static NSString *const kInboxKey = @"ZaloHTPN.posInbox";
static NSString *const kDueSeenKey = @"ZaloHTPN.dueSeen"; // đã nhắc tới giờ nào
static NSString *const kChatKey = @"ZaloHTPN.posChat";

/// Nút nhỏ nhưng vùng chạm vẫn đủ 44 điểm.
@interface HTFloatButton : UIButton
@end
@implementation HTFloatButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return CGRectContainsPoint(CGRectInset(self.bounds, -6, -6), point); }
@end

@interface HTNavigationController : UINavigationController
@property (nonatomic, copy) void (^onClose)(void);
@end

@implementation HTNavigationController
- (void)viewDidLoad {
    [super viewDidLoad];
    HTApplyLook(self); // cũng tránh màu chung mà app chủ đặt cho mọi thanh tiêu đề
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.beingDismissed && self.onClose) self.onClose();
}
@end

@interface HTRootViewController : UIViewController
- (void)refreshButton;
- (void)enteredBackground;
- (void)enteringForeground;
- (void)becameActive;
- (void)takeRequest;
@end

@implementation HTRootViewController {
    UIButton *_button;
    UIView *_cover;
    __weak UIWindow *_previousKey;
    NSString *_buttonState;
    HTFixedButton *_fixed;
    HTButtonPlace _shownPlace;
    NSString *_chatState;  // chat đang mở và phiên bản dữ liệu lúc tra thẻ gần nhất
    HTCustomer *_match;    // thẻ của chat đang mở
    BOOL _muted;           // nhóm hoặc chat không phải khách: ẩn nút
    UIView *_toast;
    NSUInteger _dueRevision;          // lần đọc lịch hẹn gần nhất
    NSArray<HTCustomer *> *_dues;     // khách đang có hẹn
    void (^_undo)(void);
    BOOL _inChat, _dragging;
    NSUInteger _tick;
    BOOL _authenticating;
    BOOL _needsUnlock;   // vừa rời app, phải mở khóa lại
    BOOL _autoPrompt;    // chỉ tự hỏi Face ID một lần mỗi lần quay lại
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    _button = [HTFloatButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *cfg = UIButtonConfiguration.filledButtonConfiguration;
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
    cfg.image = [UIImage systemImageNamed:@"person.text.rectangle"];
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsZero;
    _button.configuration = cfg;
    _button.layer.borderColor = UIColor.whiteColor.CGColor; // tách khỏi thanh tiêu đề xanh của Zalo
    _button.layer.borderWidth = 1.5;
    _button.layer.cornerRadius = kSize / 2;
    _button.accessibilityLabel = @"Khách hàng";
    [_button addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    [_button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hold:)];
    [self.view addSubview:_button];
    _fixed = [HTFixedButton new];
    _fixed.accessibilityLabel = @"Khách hàng";
    _fixed.accessibilityHint = @"Nhấn giữ để mở danh sách khách";
    [_fixed addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    [_fixed addGestureRecognizer:hold];
    [_fixed showImage:_button.configuration.image color:UIColor.systemBlueColor];
    [self.view addSubview:_fixed];
}

/// Vùng cho phép của tâm nút.
- (CGRect)area {
    CGRect r = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    return CGRectInset(r, kSize / 2 + 4, kSize / 2 + 2);
}

- (CGPoint)home {
    CGRect a = [self area];
    NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:_inChat ? kChatKey : kInboxKey];
    if (saved) {
        CGPoint p = CGPointFromString(saved);
        return CGPointMake(CGRectGetMinX(a) + MIN(MAX(p.x, 0), 1) * a.size.width, CGRectGetMinY(a) + MIN(MAX(p.y, 0), 1) * a.size.height);
    }
    CGFloat top = self.view.safeAreaInsets.top;
    // Hộp thư: trong ô Tìm kiếm, bên trái nút quét QR. Trong chat: dưới thanh tiêu đề, sát phải, để không che tên khách.
    return _inChat ? CGPointMake(CGRectGetMaxX(a) - 4, top + 44 + 8 + kSize / 2) : CGPointMake(self.view.bounds.size.width * 0.72, top + 20);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self chooseButton];
    if (_dragging) return;
    _button.bounds = CGRectMake(0, 0, kSize, kSize);
    _button.center = [self home];
}

/// Hiện đúng kiểu nút đang chọn. Nút cố định ở cùng một chỗ trên mọi màn hình.
- (void)chooseButton {
    UIWindow *w = self.view.window;
    _shownPlace = HTPlace(w);
    BOOL fixed = _shownPlace != HTButtonFloating;
    _fixed.hidden = !fixed || _muted;
    _button.hidden = fixed || _muted;
    if (fixed) [_fixed place:_shownPlace in:self.view insets:w.safeAreaInsets];
}

/// Nhấn giữ: vào thẳng danh sách khách, kể cả khi đang ở trong chat đã có thẻ.
- (void)hold:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan || self.presentedViewController) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    [self authenticate:^(BOOL ok) {
        if (ok && !self.presentedViewController) [self showCard:nil];
    }];
}

- (void)setInChat:(BOOL)inChat {
    if (inChat == _inChat) return;
    _inChat = inChat;
    if (!_dragging) [UIView animateWithDuration:0.2 animations:^{ self->_button.center = [self home]; }];
}

- (void)drag:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) _dragging = YES;
    CGPoint t = [pan translationInView:self.view];
    [pan setTranslation:CGPointZero inView:self.view];
    CGRect a = [self area];
    CGPoint c = CGPointMake(MIN(MAX(_button.center.x + t.x, CGRectGetMinX(a)), CGRectGetMaxX(a)),
                            MIN(MAX(_button.center.y + t.y, CGRectGetMinY(a)), CGRectGetMaxY(a)));
    _button.center = c;
    if (pan.state != UIGestureRecognizerStateEnded && pan.state != UIGestureRecognizerStateCancelled) return;
    _dragging = NO;
    if (a.size.width <= 0 || a.size.height <= 0) return;
    CGPoint ratio = CGPointMake((c.x - CGRectGetMinX(a)) / a.size.width, (c.y - CGRectGetMinY(a)) / a.size.height);
    [NSUserDefaults.standardUserDefaults setObject:NSStringFromCGPoint(ratio) forKey:_inChat ? kChatKey : kInboxKey];
}

#pragma mark - Khóa

- (void)authenticate:(void (^)(BOOL ok))done {
    if (!HTLockEnabled()) { done(YES); return; }
    if (_authenticating) return;
    LAContext *ctx = [LAContext new];
    NSError *error;
    if (![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&error]) {
        // Máy không đặt mật mã thì không có gì để khóa; mọi lỗi khác thì từ chối.
        done(error.code == LAErrorPasscodeNotSet);
        return;
    }
    _authenticating = YES;
    [ctx evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"Mở thông tin khách hàng"
                  reply:^(BOOL ok, NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_authenticating = NO;
            done(ok);
        });
    }];
}

- (void)open {
    if (self.presentedViewController) return;
    HTThread *thread = [HTThread currentInScene:self.view.window.windowScene];
    [thread loadAvatarInScene:self.view.window.windowScene]; // lấy trước khi màn hình bị Face ID che
    [HTPhoneScan scanVisible:thread scene:self.view.window.windowScene];
    [self authenticate:^(BOOL ok) {
        if (ok && !self.presentedViewController) [self openThread:thread];
    }];
}

#pragma mark - Đoạn chat → thẻ khách

static BOOL HTSameTitle(NSString *a, NSString *b) { return [HTFold(a) isEqualToString:HTFold(b)]; }

/// Khách gắn với đoạn chat, theo mã. Tên không cần khớp vì người dùng hay đổi biệt danh trong Zalo.
static HTCustomer *HTExactMatch(HTThread *t, NSArray<HTCustomer *> *all) {
    if (!t.key.length) return nil;
    for (HTCustomer *c in all) if ([c.threadKey isEqualToString:t.key]) return c;
    return nil;
}

/// Khách có thể là người này, cần người dùng xác nhận.
static NSArray<HTCustomer *> *HTPossibleMatches(HTThread *t, NSArray<HTCustomer *> *all) {
    NSMutableArray *out = [NSMutableArray array];
    for (HTCustomer *c in all) {
        BOOL sameKey = t.key.length && [c.threadKey isEqualToString:t.key];
        BOOL sameName = t.title.length && (HTSameTitle(c.threadTitle, t.title) || HTSameTitle(c.name, t.title));
        if (sameKey || sameName) [out addObject:c];
    }
    return out;
}

- (void)openThread:(HTThread *)thread {
    NSArray<HTCustomer *> *all = thread ? [HTStore.shared allCustomers:nil] : nil;
    if (!all) { [self showCard:nil]; return; } // không ở trong chat, hoặc lỗi dữ liệu: danh sách sẽ báo
    HTCustomer *match = HTExactMatch(thread, all);
    if (match) {
        // Mở thẻ từ đúng chat thì cập nhật luôn ảnh đại diện mới nhất.
        NSString *file = thread.avatar && thread.key.length ? HTPhotoImport(thread.avatar, nil) : nil;
        if (file) [HTStore.shared setAvatar:file for:match];
        HTEditViewController *card = [[HTEditViewController alloc] initWithCustomer:match];
        card.chatAvatar = thread.avatar;
        card.phoneSource = thread;
        if (!match.threadTitle.length) card.thread = thread;
        if (!thread.key.length) card.notice = @"Nhận theo tên chat, hãy kiểm tra đúng người";
        [self showCard:card];
        return;
    }

    // Thẻ gắn từ bản cũ chỉ có tên chat: mở luôn và nhắc Lưu để bổ sung mã.
    NSMutableArray<HTCustomer *> *byName = [NSMutableArray array];
    BOOL keyTaken = NO;
    for (HTCustomer *c in all) {
        if (thread.key.length && [c.threadKey isEqualToString:thread.key]) keyTaken = YES;
        if (thread.title.length && c.threadTitle.length && HTSameTitle(c.threadTitle, thread.title)) [byName addObject:c];
    }
    if (!keyTaken && byName.count == 1 && !byName[0].threadKey.length) {
        [self attach:byName[0] to:thread];
        return;
    }

    NSString *title = thread.title.length ? thread.title : @"Đoạn chat này";
    HTSheet *sheet = [[HTSheet alloc] initWithName:title detail:@"Chưa có thẻ khách"];
    sheet.avatar = thread.avatar;
    if (!thread.avatar) { // ảnh tải xong sau khi bảng đã mở
        __weak HTSheet *weakSheet = sheet;
        [thread whenAvatarReady:^(UIImage *image) { thread.avatar = weakSheet.avatar = image; }];
    }
    if (!keyTaken) {
        sheet.primary = @[
            [HTSheetItem title:@"Lưu nhanh" symbol:@"bolt.fill" rgb:0x1769D6 action:^{ [self quickSave:thread]; }],
            [HTSheetItem title:@"Ghi nhu cầu" symbol:@"pencil" rgb:0x23724A action:^{
                HTCustomer *c = [self store:thread];
                if (!c) return;
                HTEditViewController *card = [[HTEditViewController alloc] initWithCustomer:c];
                card.chatAvatar = thread.avatar;
                card.phoneSource = thread;
                card.startsWithNote = YES;
                [self showCard:card];
            }],
        ];
    } else {
        // Mã chat đang gắn với một thẻ tên khác: để người dùng tự kiểm tra rồi mới lưu.
        sheet.primary = @[[HTSheetItem title:@"Tạo thẻ khách mới" symbol:@"plus" rgb:0x1769D6 action:^{
            HTEditViewController *card = [[HTEditViewController alloc] initWithCustomer:[HTCustomer new]];
            card.thread = thread;
            card.chatAvatar = thread.avatar;
            card.phoneSource = thread;
            [card fillName:thread.title];
            [self showCard:card];
        }]];
    }
    NSArray<HTCustomer *> *possible = HTPossibleMatches(thread, all);
    NSMutableArray *rows = [NSMutableArray array];
    for (HTCustomer *c in [possible subarrayWithRange:NSMakeRange(0, MIN(possible.count, 3u))]) {
        NSString *who = [NSString stringWithFormat:@"Có phải %@%@?", c.name.length ? c.name : c.phone,
                         c.name.length && c.phone.length ? [@" · " stringByAppendingString:c.phone] : @""];
        [rows addObject:[HTSheetItem title:who symbol:@"person.fill.questionmark" rgb:0x1769D6 action:^{ [self attach:c to:thread]; }]];
    }
    sheet.rows = rows;
    NSMutableArray *small = [NSMutableArray array];
    if (all.count) [small addObject:[HTSheetItem title:@"Gắn khách cũ" symbol:@"link" rgb:0x7A56C9 action:^{ [self pickCustomerFor:thread]; }]];
    [small addObject:[HTSheetItem title:@"Danh sách" symbol:@"person.2.fill" rgb:0xB3640A action:^{ [self showCard:nil]; }]];
    if (!keyTaken && thread.key.length) [small addObject:[HTSheetItem title:@"Không là khách" symbol:@"person.fill.xmark" rgb:0x6B6775 action:^{
        HTSetSkipped(thread.key, title);
        [self refreshButton];
        [self toast:@"Đã ẩn nút ở chat này" undo:^{ HTSetSkipped(thread.key, nil); }];
    }]];
    sheet.small = small;
    [self hideToast];
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Lưu nhanh

/// SĐT của khách khi chắc chắn chỉ có một số, nếu không thì "".
static NSString *HTSurePhone(HTThread *t) {
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    for (HTFoundPhone *p in [HTPhoneScan phonesIn:t]) {
        if (p.sender == HTSenderProfile) return p.number;
        if (p.sender == HTSenderCustomer) [found addObject:p.number];
    }
    return found.count == 1 ? found[0] : @"";
}

/// Tạo thẻ từ những gì đã có sẵn: tên, ảnh đại diện, SĐT đang thấy. nil nếu lỗi.
- (HTCustomer *)store:(HTThread *)t {
    HTCustomer *c = [HTCustomer new];
    c.name = t.title.length ? t.title : @"Khách chưa rõ tên";
    c.phone = HTSurePhone(t);
    c.threadKey = t.key;
    c.threadLink = t.link;
    c.threadTitle = t.title;
    c.avatar = (t.avatar ? HTPhotoImport(t.avatar, nil) : nil) ?: @"";
    NSError *error;
    if ([HTStore.shared save:c error:&error]) return c;
    HTShowError(self, @"Không lưu được", error);
    return nil;
}

/// Bản mới nhất của thẻ, nil nếu đã bị xóa hoặc hoàn tác.
static HTCustomer *HTCurrent(int64_t rowID) {
    for (HTCustomer *c in [HTStore.shared allCustomers:nil]) if (c.rowID == rowID) return c;
    return nil;
}

- (void)quickSave:(HTThread *)t {
    HTCustomer *saved = [self store:t];
    if (!saved) return;
    [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
    int64_t rowID = saved.rowID;
    __weak typeof(self) weakSelf = self;
    void (^undo)(void) = ^{
        HTCustomer *c = HTCurrent(rowID);
        NSError *error;
        if (c && ![HTStore.shared remove:c error:&error]) HTShowError(weakSelf, @"Không hoàn tác được", error);
    };
    NSString *done = [@"Đã lưu " stringByAppendingString:saved.name];
    [self refreshButton];
    if (!saved.avatar.length) [t whenAvatarReady:^(UIImage *image) { // ảnh tải xong sau khi lưu
        HTCustomer *c = HTCurrent(rowID);
        NSString *file = c && !c.avatar.length ? HTPhotoImport(image, nil) : nil;
        if (file) [HTStore.shared setAvatar:file for:c];
    }];
    if (saved.phone.length) {
        [self toast:[NSString stringWithFormat:@"%@\n%@", done, saved.phone] undo:undo];
        return;
    }
    [self toast:[done stringByAppendingString:@"\nĐang tìm SĐT…"] undo:undo];
    UIView *mine = _toast;
    [HTPhoneScan scanHistory:t done:^{
        typeof(self) me = weakSelf;
        HTCustomer *c = HTCurrent(rowID);
        // Đã hoàn tác, đã có số, hoặc đang mở thẻ để sửa thì thôi; thẻ tự tìm số của nó.
        if (!me || !c || c.phone.length || me.presentedViewController) return;
        NSString *phone = HTSurePhone(t);
        if (phone.length) [HTStore.shared setPhone:phone for:c];
        [me refreshButton];
        if (me->_toast == mine) [me toast:[NSString stringWithFormat:@"%@\n%@", done, phone.length ? phone : @"Chưa thấy SĐT trong tin nhắn"] undo:undo];
    }];
}

/// Dòng báo ngắn dưới thanh tiêu đề, kèm nút Hoàn tác, tự tắt sau 6 giây.
- (void)toast:(NSString *)text undo:(void (^)(void))undo { [self toast:text button:@"Hoàn tác" seconds:6 action:undo]; }

- (void)toast:(NSString *)text button:(NSString *)name seconds:(NSTimeInterval)seconds action:(void (^)(void))undo {
    [self hideToast];
    _undo = [undo copy];
    UIVisualEffectView *box = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    box.clipsToBounds = YES;
    box.layer.cornerRadius = 14;
    UILabel *label = [UILabel new];
    label.text = text;
    label.numberOfLines = 3;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:name forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [button addTarget:self action:@selector(tapUndo) forControlEvents:UIControlEventTouchUpInside];
    [button setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [button setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, button]];
    row.spacing = 12;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = box.translatesAutoresizingMaskIntoConstraints = NO;
    [box.contentView addSubview:row];
    [self.view addSubview:box];
    UIView *in = box.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [box.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:56],
        [box.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [box.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [row.topAnchor constraintEqualToAnchor:in.topAnchor constant:6],
        [row.bottomAnchor constraintEqualToAnchor:in.bottomAnchor constant:-6],
        [row.leadingAnchor constraintEqualToAnchor:in.leadingAnchor constant:14],
        [row.trailingAnchor constraintEqualToAnchor:in.trailingAnchor constant:-14],
        [button.heightAnchor constraintEqualToConstant:44],
    ]];
    _toast = box;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) me = weakSelf;
        if (me && me->_toast == box) [me hideToast];
    });
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
}

- (void)hideToast {
    UIView *old = _toast;
    _toast = nil;
    _undo = nil;
    [UIView animateWithDuration:0.2 animations:^{ old.alpha = 0; } completion:^(BOOL ok) { [old removeFromSuperview]; }];
}

- (void)tapUndo {
    void (^undo)(void) = _undo;
    [self hideToast];
    if (undo) undo();
    [self refreshButton];
}

- (void)attach:(HTCustomer *)customer to:(HTThread *)thread {
    HTEditViewController *card = [[HTEditViewController alloc] initWithCustomer:customer];
    card.thread = thread;
    card.chatAvatar = thread.avatar;
    card.phoneSource = thread;
    card.notice = @"Kiểm tra đúng khách rồi bấm Lưu để gắn với đoạn chat này";
    [self showCard:card];
}

- (void)pickCustomerFor:(HTThread *)thread {
    HTListViewController *list = [HTListViewController new];
    __weak HTListViewController *weakList = list;
    list.onPick = ^(HTCustomer *c) {
        HTEditViewController *card = [[HTEditViewController alloc] initWithCustomer:c];
        card.thread = thread;
        card.chatAvatar = thread.avatar;
        card.phoneSource = thread;
        card.notice = @"Kiểm tra đúng khách rồi bấm Lưu để gắn với đoạn chat này";
        UINavigationController *nav = weakList.navigationController;
        // Thay danh sách chọn bằng danh sách thường, để bấm Lưu xong quay về đúng chỗ.
        [nav setViewControllers:@[[HTListViewController new], card] animated:YES];
    };
    [self present:@[list]];
}

/// Chat đã có thẻ: nút theo màu nhãn. Chưa có thẻ: nút mờ. Nhóm hoặc không phải khách: ẩn nút.
/// Nhắc ngay trong app khi vừa tới giờ hẹn, vì app đang mở thì iOS có thể không hiện thông báo.
- (void)checkDue {
    if (!_dues || _dueRevision != HTStore.shared.revision) {
        NSArray<HTCustomer *> *all = [HTStore.shared allCustomers:nil];
        if (!all) return;
        _dueRevision = HTStore.shared.revision;
        _dues = [all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(HTCustomer *c, NSDictionary *b) { return c.dueAt != nil; }]];
    }
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    NSDate *now = [NSDate date], *seen = [ud objectForKey:kDueSeenKey];
    if (![seen isKindOfClass:NSDate.class]) { [ud setObject:now forKey:kDueSeenKey]; return; }
    HTCustomer *last = nil;
    NSUInteger count = 0;
    for (HTCustomer *c in _dues) {
        if ([c.dueAt compare:seen] != NSOrderedDescending || [c.dueAt compare:now] == NSOrderedDescending) continue;
        count++;
        if (!last || [c.dueAt compare:last.dueAt] == NSOrderedDescending) last = c;
    }
    if (!last) return;
    [ud setObject:now forKey:kDueSeenKey];
    NSString *name = last.name.length ? last.name : last.phone;
    NSString *text = count > 1 ? [NSString stringWithFormat:@"%lu khách đến hẹn", (unsigned long)count]
        : HTLockEnabled() ? @"Có một khách đến hẹn" : [NSString stringWithFormat:@"Đến hẹn: %@\n%@", name, last.dueText];
    int64_t rowID = last.rowID;
    [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeWarning];
    __weak typeof(self) weakSelf = self;
    [self toast:text button:count > 1 ? @"Xem" : @"Mở thẻ" seconds:15 action:^{
        [weakSelf authenticate:^(BOOL ok) {
            HTCustomer *c = count > 1 ? nil : HTCurrent(rowID);
            if (ok && !weakSelf.presentedViewController) [weakSelf showCard:c ? [[HTEditViewController alloc] initWithCustomer:c] : nil];
        }];
    }];
}

- (void)refreshButton {
    if (self.presentedViewController || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    // Chế độ nguồn điện thấp: 2 giây kiểm tra một lần thay vì nửa giây.
    _tick++;
    if (NSProcessInfo.processInfo.lowPowerModeEnabled && _tick % 4) return;
    if (_tick % 20 == 0) [self checkDue];
    HTThread *t = [HTThread currentInScene:self.view.window.windowScene];
    [self setInChat:t != nil];
    if (_shownPlace != HTPlace(self.view.window)) [self chooseButton]; // vừa đổi trong cài đặt
    NSString *chat = [NSString stringWithFormat:@"%lu|%d|%@|%@|%@", (unsigned long)HTStore.shared.revision, HTIsSkipped(t), t.key ?: @"-", t.title ?: @"-", t.link ?: @"-"];
    BOOL changed = ![chat isEqualToString:_chatState];
    if (changed) {
        _chatState = chat;
        HTShareExport();
        _match = t ? HTExactMatch(t, [HTStore.shared allCustomers:nil] ?: @[]) : nil;
        if (_match && t.title.length && ![t.title isEqualToString:_match.threadTitle]) [HTStore.shared setThreadTitle:t.title for:_match];
        BOOL muted = !_match && HTIsSkipped(t);
        if (muted != _muted) { _muted = muted; [self chooseButton]; }
    }
    HTCustomer *c = _match;
    // Chỉ đọc tin nhắn của khách đã có thẻ mà thẻ chưa có SĐT. Chat khác thì không đọc gì cho tới khi bấm nút.
    BOOL phone = NO;
    if (c && !c.phone.length) {
        if (changed) [HTPhoneScan scanHistory:t done:nil];
        if (_tick % 2 == 0) [HTPhoneScan scanIfChanged:t scene:self.view.window.windowScene];
        phone = ({ HTSender f = [HTPhoneScan phonesIn:t].firstObject.sender; f == HTSenderCustomer || f == HTSenderProfile; });
    }
    NSString *state = [NSString stringWithFormat:@"%d|%@", phone, chat];
    if ([state isEqualToString:_buttonState]) return;
    _buttonState = state;
    UIButtonConfiguration *cfg = _button.configuration;
    // Khách vừa cho số mà thẻ chưa có số: đổi biểu tượng để nhắc.
    BOOL remind = phone && !c.phone.length;
    cfg.image = [UIImage systemImageNamed:remind ? @"phone.fill.badge.plus" : c ? @"person.crop.circle.badge.checkmark" : t ? @"person.crop.circle.badge.plus" : @"person.text.rectangle"];
    BOOL dim = t && !c;
    cfg.baseBackgroundColor = c ? HTColor([HTStore.shared labelWithID:c.labelID].rgb) : dim ? UIColor.systemGrayColor : UIColor.systemBlueColor;
    _button.configuration = cfg;
    _button.alpha = dim ? 0.5 : 0.95;
    _fixed.dimmed = dim;
    [_fixed showImage:cfg.image color:remind ? UIColor.systemGreenColor : cfg.baseBackgroundColor];
    _button.accessibilityLabel = remind ? @"Đã thấy số điện thoại khách gửi, mở thẻ" : c ? @"Mở thẻ khách của chat này" : t ? @"Thêm khách từ chat này" : @"Khách hàng";
    _fixed.accessibilityLabel = _button.accessibilityLabel;
}

- (void)showCard:(HTEditViewController *)card {
    HTListViewController *list = [HTListViewController new];
    [self present:card ? @[list, card] : @[list]];
}

- (void)present:(NSArray<UIViewController *> *)stack {
    [self hideToast];
    HTNavigationController *nav = [HTNavigationController new];
    nav.viewControllers = stack;
    __weak typeof(self) weakSelf = self;
    nav.onClose = ^{ [weakSelf closed]; };
    for (UIWindow *w in self.view.window.windowScene.windows)
        if (w.isKeyWindow && w != self.view.window) _previousKey = w;
    _needsUnlock = NO;
    [self presentViewController:nav animated:YES completion:nil];
    [self.view.window makeKeyWindow]; // cần để bàn phím nhập vào cửa sổ này
}

/// App kia vừa nhờ mở chat hoặc thẻ của một khách.
- (void)takeRequest {
    int64_t rowID = 0;
    BOOL card = NO;
    if (!HTShareTakeRequest(&rowID, &card)) return;
    void (^go)(void) = ^{
        HTCustomer *c = HTCurrent(rowID);
        if (!c) { HTShowError(self, @"Khách này không còn trong danh sách", nil); return; }
        if (!card) { HTOpenChatInScene(c, self.view.window.windowScene); return; }
        [self authenticate:^(BOOL ok) {
            if (ok && !self.presentedViewController) [self showCard:[[HTEditViewController alloc] initWithCustomer:c]];
        }];
    };
    // App vừa mở từ đầu thì chờ giao diện sẵn sàng.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((HTJustLaunched() ? 3 : 0.6) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        // Đang mở thẻ khách để sửa dở thì không tự đóng, tránh mất nội dung.
        UINavigationController *nav = (id)self.presentedViewController;
        if (!nav) { go(); return; }
        BOOL list = [nav isKindOfClass:UINavigationController.class] && [nav.topViewController isKindOfClass:HTListViewController.class];
        if (list || [nav isKindOfClass:HTSheet.class])
            [nav dismissViewControllerAnimated:NO completion:go];
    });
}

- (void)closed {
    [self hideCover];
    _needsUnlock = NO;
    [_previousKey makeKeyWindow];
    [self refreshButton];
}

#pragma mark - Che nội dung

- (void)showCover {
    UIWindow *w = self.view.window;
    if (!self.presentedViewController || !w) return;
    if (!_cover) {
        _cover = [[UIView alloc] initWithFrame:w.bounds];
        _cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _cover.backgroundColor = HTBackground(NO);
        _cover.accessibilityViewIsModal = YES;
        UIButton *unlock = [UIButton buttonWithType:UIButtonTypeSystem];
        UIButtonConfiguration *cfg = UIButtonConfiguration.tintedButtonConfiguration;
        cfg.title = @"Mở khóa";
        cfg.image = [UIImage systemImageNamed:@"lock.fill"];
        cfg.imagePadding = 8;
        unlock.configuration = cfg;
        [unlock addTarget:self action:@selector(unlock) forControlEvents:UIControlEventTouchUpInside];
        unlock.translatesAutoresizingMaskIntoConstraints = NO;
        [_cover addSubview:unlock];
        [NSLayoutConstraint activateConstraints:@[
            [unlock.centerXAnchor constraintEqualToAnchor:_cover.centerXAnchor],
            [unlock.centerYAnchor constraintEqualToAnchor:_cover.centerYAnchor],
        ]];
    }
    _cover.frame = w.bounds;
    [w endEditing:YES];
    [w addSubview:_cover];
}

- (void)hideCover { [_cover removeFromSuperview]; }

- (void)unlock {
    [self authenticate:^(BOOL ok) {
        if (!ok) return;
        self->_needsUnlock = NO;
        [self hideCover];
    }];
}

- (void)enteredBackground {
    // Chỉ che khi thật sự rời app và đang bật khóa. Hộp gọi điện, Face ID, thông báo cũng làm app
    // tạm mất tiêu điểm nhưng không phải rời app. iOS chụp ảnh đa nhiệm sau hàm này nên vẫn được che.
    if (!self.presentedViewController || !HTLockEnabled()) return;
    _needsUnlock = YES;
    [self showCover];
}

- (void)enteringForeground { _autoPrompt = _needsUnlock; }

- (void)becameActive {
    _tick = 19; // lần kiểm tra kế tiếp sẽ xem lịch hẹn
    if (!_needsUnlock) { [self hideCover]; return; }
    if (!_autoPrompt) return;
    _autoPrompt = NO;
    [self unlock];
}

@end

@implementation HTOverlayWindow

static HTOverlayWindow *gWindow;

+ (void)install {
    UIWindowScene *scene;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        if (!scene || s.activationState == UISceneActivationStateForegroundActive) scene = (UIWindowScene *)s;
    }
    if (!scene) return;
    if (gWindow) {
        if (gWindow.windowScene != scene && gWindow.windowScene.activationState != UISceneActivationStateForegroundActive)
            gWindow.windowScene = scene;
        if (gWindow.hidden) gWindow.hidden = NO;
        return;
    }
    gWindow = [[HTOverlayWindow alloc] initWithWindowScene:scene];
    gWindow.windowLevel = UIWindowLevelAlert - 1;
    gWindow.backgroundColor = UIColor.clearColor;
    gWindow.overrideUserInterfaceStyle = HTStyle();
    gWindow.rootViewController = [HTRootViewController new];
    gWindow.hidden = NO;
}

// Chạm ngoài nút nổi thì trả về cho Zalo.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (self.rootViewController.presentedViewController) return hit;
    return [hit isDescendantOfView:self.rootViewController.view] && hit != self.rootViewController.view ? hit : nil;
}

- (BOOL)canBecomeKeyWindow { return self.rootViewController.presentedViewController != nil; }

// Phương thức riêng của UIKit: để Zalo tự quyết định thanh trạng thái.
- (BOOL)_canAffectStatusBarAppearance { return NO; }

@end

__attribute__((constructor)) static void HTInit(void) {
    if ([NSBundle.mainBundle.bundlePath hasSuffix:@".appex"]) return;
    @autoreleasepool {
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        NSOperationQueue *main = NSOperationQueue.mainQueue;
        HTRootViewController * (^root)(void) = ^{ return (HTRootViewController *)gWindow.rootViewController; };
        [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:main usingBlock:^(NSNotification *n) {
            [HTOverlayWindow install];
            [root() becameActive];
            [root() takeRequest];
        }];
        [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:main usingBlock:^(NSNotification *n) {
            HTShareExport();
            HTReminderSync(); // app chủ có thể đã xóa hết thông báo đang chờ
            [root() enteredBackground];
        }];
        [nc addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:main usingBlock:^(NSNotification *n) {
            [root() enteringForeground];
        }];
        // Bản dò đầu tiên chỉ dựa vào thông báo "app đã mở" thì nút không hiện trong Zalo, nên kiểm tra định kỳ.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), main.underlyingQueue ?: dispatch_get_main_queue(), ^{
            NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
                [HTOverlayWindow install];
                [root() refreshButton];
            }];
            timer.tolerance = 0.1;
        });
    }
}
