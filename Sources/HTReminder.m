#import "HTUI.h"
#import <UserNotifications/UserNotifications.h>

static NSString *const kPrefix = @"htpn.due.";

NSString *HTDueWhen(NSDate *date) {
    NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    NSDateFormatter *df = [NSDateFormatter new];
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    df.dateFormat = @"HH:mm";
    NSString *time = [df stringFromDate:date], *day;
    if ([cal isDateInToday:date]) day = @"Hôm nay";
    else if ([cal isDateInTomorrow:date]) day = @"Ngày mai";
    else if ([cal isDateInYesterday:date]) day = @"Hôm qua";
    else {
        df.dateFormat = @"dd/MM";
        NSInteger w = [cal component:NSCalendarUnitWeekday fromDate:date];
        day = [NSString stringWithFormat:@"%@ %@", w == 1 ? @"CN" : [NSString stringWithFormat:@"T%ld", (long)w], [df stringFromDate:date]];
    }
    return [NSString stringWithFormat:@"%@%@ %@", date.timeIntervalSinceNow < 0 ? @"Quá hẹn · " : @"", day, time];
}

void HTReminderSync(void) {
    NSMutableDictionary<NSString *, HTCustomer *> *wanted = [NSMutableDictionary dictionary];
    NSArray<HTCustomer *> *all = [HTStore.shared allCustomers:nil];
    if (!all) return; // đọc lỗi thì giữ nguyên các thông báo đã đặt
    NSMutableArray<HTCustomer *> *soon = [NSMutableArray array];
    for (HTCustomer *c in all) if (c.dueAt.timeIntervalSinceNow > 1) [soon addObject:c];
    [soon sortUsingComparator:^NSComparisonResult(HTCustomer *a, HTCustomer *b) { return [a.dueAt compare:b.dueAt]; }];
    // iOS chỉ giữ 64 thông báo cho cả app, để dành chỗ cho app chủ. Lần mở app sau sẽ đặt tiếp phần còn lại.
    for (HTCustomer *c in [soon subarrayWithRange:NSMakeRange(0, MIN(soon.count, 30u))])
        wanted[[kPrefix stringByAppendingFormat:@"%lld", c.rowID]] = c;
    BOOL hide = HTLockEnabled();
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    [center getPendingNotificationRequestsWithCompletionHandler:^(NSArray<UNNotificationRequest *> *pending) {
        NSMutableArray *stale = [NSMutableArray array];
        for (UNNotificationRequest *r in pending)
            if ([r.identifier hasPrefix:kPrefix] && !wanted[r.identifier]) [stale addObject:r.identifier];
        if (stale.count) [center removePendingNotificationRequestsWithIdentifiers:stale];
        NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
        [wanted enumerateKeysAndObjectsUsingBlock:^(NSString *key, HTCustomer *c, BOOL *stop) {
            UNMutableNotificationContent *content = [UNMutableNotificationContent new];
            NSString *name = c.name.length ? c.name : c.phone, *what = c.dueText.length ? c.dueText : @"Liên hệ khách";
            // Đang bật khóa Face ID thì không để lộ tên khách ngoài màn hình khóa.
            content.title = hide ? @"Đến hẹn với một khách" : [@"Đến hẹn: " stringByAppendingString:name];
            content.body = hide ? @"Mở app để xem." : c.note.length ? [NSString stringWithFormat:@"%@\n%@", what, c.note] : what;
            content.sound = UNNotificationSound.defaultSound;
            NSDateComponents *at = [cal components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond
                                          fromDate:c.dueAt];
            UNNotificationTrigger *trigger = [UNCalendarNotificationTrigger triggerWithDateMatchingComponents:at repeats:NO];
            [center addNotificationRequest:[UNNotificationRequest requestWithIdentifier:key content:content trigger:trigger] withCompletionHandler:nil];
        }];
    }];
}

BOOL HTSetDue(HTCustomer *c, NSDate *date, NSString *text) {
    NSDate *old = c.dueAt;
    NSString *oldText = c.dueText;
    c.dueAt = date;
    c.dueText = date ? text : @"";
    if (![HTStore.shared saveExtras:c]) {
        c.dueAt = old;
        c.dueText = oldText;
        return NO;
    }
    [UNUserNotificationCenter.currentNotificationCenter removeDeliveredNotificationsWithIdentifiers:@[[kPrefix stringByAppendingFormat:@"%lld", c.rowID]]];
    HTReminderSync();
    return YES;
}

@implementation HTReminderViewController {
    HTCustomer *_customer;
    void (^_done)(void);
    UITextField *_what;
    UIDatePicker *_picker;
}

+ (void)showFor:(HTCustomer *)customer from:(UIViewController *)from done:(void (^)(void))done {
    HTReminderViewController *me = [HTReminderViewController new];
    me->_customer = customer;
    me->_done = [done copy];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:me];
    nav.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    nav.sheetPresentationController.prefersGrabberVisible = YES;
    [from presentViewController:nav animated:YES completion:nil];
}

- (UIButton *)box:(NSString *)title color:(UIColor *)color action:(void (^)(void))action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *cfg = UIButtonConfiguration.grayButtonConfiguration;
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]}];
    cfg.titleLineBreakMode = NSLineBreakByTruncatingTail;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    cfg.background.cornerRadius = 8;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(4, 4, 4, 4);
    cfg.baseForegroundColor = color;
    b.configuration = cfg;
    [b.heightAnchor constraintEqualToConstant:40].active = YES;
    [b addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) { action(); }] forControlEvents:UIControlEventTouchUpInside];
    return b;
}

static UIStackView *HTRow(NSArray *views) {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.distribution = UIStackViewDistributionFillEqually;
    s.spacing = 8;
    return s;
}

/// Giờ đã chọn của ngày cách hôm nay days ngày.
static NSDate *HTAt(NSInteger days, NSInteger hour) {
    NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    NSDate *day = [cal dateByAddingUnit:NSCalendarUnitDay value:days toDate:[cal startOfDayForDate:[NSDate date]] options:0];
    return [cal dateBySettingHour:hour minute:0 second:0 ofDate:day options:0];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [@"Nhắc hẹn · " stringByAppendingString:_customer.name.length ? _customer.name : _customer.phone];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Hủy" style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Lưu" style:UIBarButtonItemStyleDone target:self action:@selector(save)];

    _what = [UITextField new];
    _what.borderStyle = UITextBorderStyleRoundedRect;
    _what.placeholder = @"Việc cần làm";
    _what.text = _customer.dueText.length ? _customer.dueText : @"Gọi lại";
    _what.clearButtonMode = UITextFieldViewModeWhileEditing;
    _what.returnKeyType = UIReturnKeyDone;
    [_what addTarget:_what action:@selector(resignFirstResponder) forControlEvents:UIControlEventEditingDidEndOnExit];
    [_what.heightAnchor constraintEqualToConstant:42].active = YES;
    __weak typeof(self) weakSelf = self;
    NSMutableArray *jobs = [NSMutableArray array], *times = [NSMutableArray array];
    for (NSString *job in @[@"Gọi lại", @"Xem nhà", @"Gửi nhà", @"Thu tiền"])
        [jobs addObject:[self box:job color:UIColor.labelColor action:^{
            typeof(self) me = weakSelf;
            if (me) me->_what.text = job;
        }]];

    _picker = [UIDatePicker new];
    _picker.datePickerMode = UIDatePickerModeDateAndTime;
    _picker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    _picker.locale = [NSLocale localeWithLocaleIdentifier:@"vi_VN"];
    _picker.minuteInterval = 5;
    _picker.minimumDate = [NSDate date];
    BOOL evening = HTAt(0, 19).timeIntervalSinceNow > 600;
    NSArray *quick = @[@[@"1 giờ nữa", [NSDate dateWithTimeIntervalSinceNow:3600]], @[evening ? @"Tối nay 19h" : @"Tối mai 19h", HTAt(evening ? 0 : 1, 19)],
                       @[@"Sáng mai 9h", HTAt(1, 9)], @[@"3 ngày nữa", HTAt(3, 9)]];
    for (NSArray *q in quick)
        [times addObject:[self box:q[0] color:HTAccent() action:^{
            typeof(self) me = weakSelf;
            if (me) [me->_picker setDate:q[1] animated:YES];
        }]];
    _picker.date = _customer.dueAt.timeIntervalSinceNow > 0 ? _customer.dueAt : HTAt(1, 9);

    NSMutableArray *lines = [@[_what, HTRow(jobs), HTRow(times), _picker] mutableCopy];
    if (_customer.dueAt) [lines addObject:[self box:@"Đã xong, bỏ lịch hẹn" color:UIColor.systemRedColor action:^{ [weakSelf apply:nil]; }]];
    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:lines];
    all.axis = UILayoutConstraintAxisVertical;
    all.spacing = 10;
    all.translatesAutoresizingMaskIntoConstraints = NO;
    UIScrollView *scroll = [UIScrollView new];
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    [scroll addSubview:all];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor], [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [all.topAnchor constraintEqualToAnchor:content.topAnchor constant:12], [all.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-20],
        [all.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16], [all.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [all.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)save {
    if (_picker.date.timeIntervalSinceNow < 5) {
        HTShowError(self, @"Giờ này đã qua, bạn chọn giờ khác nhé.", nil);
        return;
    }
    // Hỏi quyền thông báo trước; không được cấp thì vẫn lưu lịch và nói rõ.
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    [center requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge
                          completionHandler:^(BOOL granted, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (granted) { [self apply:self->_picker.date]; return; }
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"App này đang tắt thông báo"
                message:@"Lịch hẹn vẫn được lưu và nhắc khi bạn mở app, nhưng iPhone sẽ không báo lúc app đang đóng. Bật ở Cài đặt → Thông báo."
                preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"Vẫn lưu" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self apply:self->_picker.date]; }]];
            [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:a animated:YES completion:nil];
        });
    }];
}

- (void)apply:(NSDate *)date {
    if (date) date = [NSDate dateWithTimeIntervalSince1970:floor(date.timeIntervalSince1970 / 60) * 60]; // bỏ phần giây
    NSString *text = [_what.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!HTSetDue(_customer, date, text)) { HTShowError(self, @"Không lưu được lịch hẹn", nil); return; }
    [self dismissViewControllerAnimated:YES completion:_done];
}

@end
