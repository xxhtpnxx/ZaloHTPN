#import "HTUI.h"
#import "HTBackup.h"
#import "HTParser.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const kLockOffKey = @"ZaloHTPN.lockOff";

void HTShowError(UIViewController *from, NSString *title, NSError *error) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:error.localizedDescription
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [from presentViewController:a animated:YES completion:nil];
}

BOOL HTLockEnabled(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:kLockOffKey]; }
void HTSetLockEnabled(BOOL enabled) { [NSUserDefaults.standardUserDefaults setBool:!enabled forKey:kLockOffKey]; }

static NSString *const kStyleKey = @"ZaloHTPN.style";

UIUserInterfaceStyle HTStyle(void) {
    NSInteger s = [NSUserDefaults.standardUserDefaults integerForKey:kStyleKey];
    return s == UIUserInterfaceStyleLight || s == UIUserInterfaceStyleDark ? s : UIUserInterfaceStyleUnspecified;
}

void HTSetDark(BOOL dark, UIWindow *window) {
    [NSUserDefaults.standardUserDefaults setInteger:dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight forKey:kStyleKey];
    if (!window) return;
    [UIView transitionWithView:window duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                    animations:^{ window.overrideUserInterfaceStyle = HTStyle(); } completion:nil];
}

void HTCall(NSString *phone) {
    NSCharacterSet *drop = [NSCharacterSet characterSetWithCharactersInString:@"+0123456789"].invertedSet;
    NSString *num = [[phone ?: @"" componentsSeparatedByCharactersInSet:drop] componentsJoinedByString:@""];
    NSURL *url = num.length ? [NSURL URLWithString:[@"tel:" stringByAppendingString:num]] : nil;
    if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}

NSString *HTWhen(NSDate *date) {
    static NSDateFormatter *df;
    if (!df) {
        df = [NSDateFormatter new];
        df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; // luôn 24 giờ, dương lịch
    }
    df.timeZone = NSTimeZone.localTimeZone;
    NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    if ([cal isDateInToday:date]) df.dateFormat = @"'Hôm nay' HH:mm";
    else if ([cal isDateInYesterday:date]) df.dateFormat = @"'Hôm qua' HH:mm";
    else df.dateFormat = [cal isDate:date equalToDate:[NSDate date] toUnitGranularity:NSCalendarUnitYear] ? @"dd/MM HH:mm" : @"dd/MM/yyyy HH:mm";
    return [df stringFromDate:date];
}

#pragma mark - Dòng khách

/// Bản ngắn cho danh sách: "18:34", "Hôm qua", "25/12", "25/12/25".
static NSString *HTShortWhen(NSDate *date) {
    NSArray<NSString *> *p = [HTWhen(date) componentsSeparatedByString:@" "];
    if ([p[0] isEqualToString:@"Hôm"]) return [p[1] isEqualToString:@"nay"] ? p.lastObject : @"Hôm qua";
    return p[0].length == 10 ? [p[0] stringByReplacingCharactersInRange:NSMakeRange(6, 2) withString:@""] : p[0];
}

/// Dòng gọn: ảnh, chấm màu nhãn + tên, giờ lưu; bên dưới là nhu cầu; bên phải là nút gọi và mở chat.
@interface HTCustomerCell : UITableViewCell
@property (nonatomic, copy) void (^onChat)(void);
- (void)show:(HTCustomer *)c;
@end

@implementation HTCustomerCell {
    UIImageView *_photo, *_dot;
    UILabel *_name, *_note, *_time;
    UIButton *_chat, *_phone;
    NSString *_number;
    NSString *_file;
}

- (UIButton *)icon:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *w = [b.widthAnchor constraintEqualToConstant:42];
    w.priority = 999; // nhường khi nút bị ẩn
    [NSLayoutConstraint activateConstraints:@[w, [b.heightAnchor constraintEqualToConstant:44]]];
    return b;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
    if ((self = [super initWithStyle:style reuseIdentifier:reuse])) {
        self.backgroundColor = UIColor.clearColor; // để lộ màu nền đã chọn
        self.separatorInset = UIEdgeInsetsMake(0, 72, 0, 0);
        _photo = [UIImageView new];
        _photo.clipsToBounds = YES;
        _photo.backgroundColor = UIColor.tertiarySystemFillColor;
        _dot = [UIImageView new];
        [_dot setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_dot setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        _name = [UILabel new];
        _name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        [_name setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        _time = [UILabel new];
        _time.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        [_time setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_time setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        _note = [UILabel new];
        _note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        _note.numberOfLines = 2;
        UIStackView *top = [[UIStackView alloc] initWithArrangedSubviews:@[_dot, _name, _time]];
        top.spacing = 6;
        top.alignment = UIStackViewAlignmentCenter;
        UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[top, _note]];
        text.axis = UILayoutConstraintAxisVertical;
        text.spacing = 2;
        _phone = [self icon:@selector(call)];
        _chat = [self icon:@selector(chat)];
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_photo, text, _phone, _chat]];
        [row setCustomSpacing:10 afterView:_photo];
        [row setCustomSpacing:4 afterView:text];
        row.alignment = UIStackViewAlignmentCenter;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:row];
        UIView *c = self.contentView;
        [NSLayoutConstraint activateConstraints:@[
            [_photo.widthAnchor constraintEqualToConstant:46],
            [_photo.heightAnchor constraintEqualToConstant:46],
            [row.topAnchor constraintEqualToAnchor:c.topAnchor constant:7],
            [row.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-7],
            [row.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:16],
            [row.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-6],
        ]];
    }
    return self;
}

- (void)call { HTCall(_number); }

- (void)chat { if (self.onChat) self.onChat(); }

- (void)show:(HTCustomer *)c {
    HTLabel *label = [HTStore.shared labelWithID:c.labelID];
    _dot.image = HTDot(label.rgb);
    _name.text = c.name.length ? c.name : c.phone;
    _time.text = HTShortWhen(c.createdAt);
    _time.textColor = HTSecondary();

    // Nhu cầu trong ghi chú; chưa ghi thì hiện địa chỉ, rồi tới SĐT.
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *note = [[c.note stringByTrimmingCharactersInSet:space] stringByReplacingOccurrencesOfString:@"\n" withString:@" · "];
    NSString *other = c.address.length ? [c.address stringByReplacingOccurrencesOfString:@"\n" withString:@", "] : c.name.length ? c.phone : @"";
    _note.text = note.length ? note : other.length ? other : @"Chưa ghi nhu cầu";
    _note.textColor = note.length ? UIColor.labelColor : HTSecondary();

    BOOL linked = c.threadKey.length || c.threadTitle.length;
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:18];
    [_chat setImage:[UIImage systemImageNamed:linked ? @"bubble.left.fill" : @"link" withConfiguration:size] forState:UIControlStateNormal];
    _chat.tintColor = linked ? HTAccent() : HTSecondary();
    _chat.accessibilityLabel = linked ? @"Mở chat" : @"Gắn chat";
    _chat.hidden = !self.onChat;
    _number = c.phone;
    [_phone setImage:[UIImage systemImageNamed:@"phone.fill" withConfiguration:size] forState:UIControlStateNormal];
    _phone.tintColor = UIColor.systemGreenColor;
    _phone.hidden = !c.phone.length || !self.onChat;
    _phone.accessibilityLabel = [@"Gọi " stringByAppendingString:c.phone];
    _name.accessibilityLabel = [NSString stringWithFormat:@"%@, nhãn %@", _name.text, label.name];

    // Ưu tiên ảnh đại diện (tròn); chưa có thì dùng ảnh đầu tiên trong thẻ (bo góc).
    _file = c.avatar.length ? c.avatar : c.photos.firstObject;
    _photo.layer.cornerRadius = c.avatar.length || !_file ? 23 : 9;
    _photo.tintColor = HTSecondary();
    _photo.image = [UIImage systemImageNamed:@"person.fill"];
    _photo.contentMode = UIViewContentModeCenter;
    if (!_file) return;
    NSString *file = _file;
    __weak typeof(self) weakSelf = self;
    HTPhotoLoad(file, 260, ^(UIImage *image) {
        typeof(self) me = weakSelf;
        if (!image || !me || ![me->_file isEqualToString:file]) return;
        me->_photo.contentMode = UIViewContentModeScaleAspectFill;
        me->_photo.image = image;
    });
}

@end

#pragma mark - Danh sách

@interface HTListViewController () <UISearchResultsUpdating, UIDocumentPickerDelegate, UIColorPickerViewControllerDelegate>
@end

@implementation HTListViewController {
    NSArray<HTCustomer *> *_all;
    NSArray<HTCustomer *> *_shown;
    int64_t _filter; // -1 = tất cả
    UISearchController *_search;
    UIBarButtonItem *_moreItem;
    HTChipBar *_chips;
    UILabel *_count;
    UISwitch *_dark;
    UIButton *_palette;
    NSArray<UIView *> *_dim; // các view dùng màu chữ phụ
    UIButton *_remind;
    UILabel *_empty;
}

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStylePlain])) _filter = -1;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.onPick ? @"Chọn khách" : @"Khách hàng";

    _search = [[UISearchController alloc] initWithSearchResultsController:nil];
    _search.searchResultsUpdater = self;
    _search.obscuresBackgroundDuringPresentation = NO;
    _search.searchBar.placeholder = @"Tên, SĐT, địa chỉ, ghi chú";
    self.navigationItem.searchController = _search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    __weak typeof(self) weakSelf = self;
    if (!self.onPick) {
        UIAction *blank = [UIAction actionWithTitle:@"Thêm khách mới" image:[UIImage systemImageNamed:@"person.badge.plus"]
                                         identifier:nil handler:^(__kindof UIAction *a) { [weakSelf addFromClipboard:NO]; }];
        UIAction *paste = [UIAction actionWithTitle:@"Thêm từ tin nhắn đã copy" image:[UIImage systemImageNamed:@"doc.on.clipboard"]
                                         identifier:nil handler:^(__kindof UIAction *a) { [weakSelf addFromClipboard:YES]; }];
        UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"]
                                                                 menu:[UIMenu menuWithChildren:@[blank, paste]]];
        add.accessibilityLabel = @"Thêm khách";
        _moreItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"] menu:nil];
        _moreItem.accessibilityLabel = @"Tùy chọn";
        self.navigationItem.rightBarButtonItems = @[add, _moreItem];
        [self rebuildMenu];
    }
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Đóng" style:UIBarButtonItemStylePlain
                                                                            target:self action:@selector(close)];

    _chips = [[HTChipBar alloc] initWithFrame:CGRectMake(0, 0, 320, HTChipBarHeight)];
    _chips.host = self;
    _chips.showsAll = YES;
    _chips.selectedID = _filter;
    _chips.onPick = ^(int64_t labelID) { [weakSelf applyFilter:labelID]; };
    _chips.onChange = ^{ [weakSelf reload]; };
    self.tableView.tableHeaderView = [self header];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.tableView registerClass:HTCustomerCell.class forCellReuseIdentifier:@"c"];

    _empty = [UILabel new];
    _empty.numberOfLines = 0;
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.textColor = UIColor.secondaryLabelColor;
    _empty.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
}

/// Nhãn, rồi tới số khách và công tắc sáng tối.
- (UIView *)header {
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, HTChipBarHeight + 44)];
    _chips.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [box addSubview:_chips];
    _count = [UILabel new];
    _count.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    _count.textColor = UIColor.secondaryLabelColor;
    _dark = [UISwitch new];
    _dark.onTintColor = UIColor.systemIndigoColor;
    _dark.accessibilityLabel = @"Chế độ tối";
    [_dark addTarget:self action:@selector(toggleDark) forControlEvents:UIControlEventValueChanged];
    UIImageView *sun = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sun.max.fill"]];
    UIImageView *moon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"moon.fill"]];
    _dim = @[sun, moon];
    UIButtonConfiguration *remind = UIButtonConfiguration.tintedButtonConfiguration;
    remind.attributedTitle = [[NSAttributedString alloc] initWithString:@"Nên sao lưu"
                                                             attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]}];
    remind.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    remind.contentInsets = NSDirectionalEdgeInsetsMake(5, 10, 5, 10);
    remind.baseBackgroundColor = remind.baseForegroundColor = UIColor.systemOrangeColor;
    _remind = [UIButton buttonWithConfiguration:remind primaryAction:nil];
    [_remind addTarget:self action:@selector(backup) forControlEvents:UIControlEventTouchUpInside];
    _remind.hidden = YES;
    _palette = [UIButton buttonWithType:UIButtonTypeSystem];
    [_palette setImage:[UIImage systemImageNamed:@"paintpalette"] forState:UIControlStateNormal];
    _palette.accessibilityLabel = @"Chọn màu nền";
    _palette.showsMenuAsPrimaryAction = YES;
    [NSLayoutConstraint activateConstraints:@[[_palette.widthAnchor constraintEqualToConstant:40], [_palette.heightAnchor constraintEqualToConstant:40]]];
    UIView *space = [UIView new];
    [space setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_count, _remind, space, _palette, sun, _dark, moon]];
    row.spacing = 8;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:row];
    // Bảng có lúc rộng bằng 0 khi vừa tạo, nên mép phải để dưới mức bắt buộc.
    NSLayoutConstraint *right = [row.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-16];
    right.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        right,
        [row.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:16],
        [row.topAnchor constraintEqualToAnchor:box.topAnchor constant:HTChipBarHeight - 2],
        [row.heightAnchor constraintEqualToConstant:40],
    ]];
    return box;
}

- (void)toggleDark {
    HTSetDark(_dark.on, self.view.window);
    [self rebuildPalette];
}

- (void)rebuildPalette {
    __weak typeof(self) weakSelf = self;
    UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:_dark.on ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight];
    UIAction *full = [UIAction actionWithTitle:@"Bảng màu đầy đủ…" image:HTTone() == HTCustomTone ? HTToneSwatch(HTCustomTone, traits) : [UIImage systemImageNamed:@"eyedropper"]
                                    identifier:nil handler:^(__kindof UIAction *x) { [weakSelf pickColor]; }];
    full.state = HTTone() == HTCustomTone ? UIMenuElementStateOn : UIMenuElementStateOff;
    NSMutableArray *items = [NSMutableArray array];
    for (NSInteger i = 0; i < HTToneCount; i++) {
        UIAction *a = [UIAction actionWithTitle:HTToneName(i) image:HTToneSwatch(i, traits) identifier:nil handler:^(__kindof UIAction *x) {
            HTSetTone(i);
            [weakSelf applyTone];
            [weakSelf rebuildPalette];
        }];
        a.state = i == HTTone() ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:a];
    }
    UIMenu *ready = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:items];
    _palette.menu = [UIMenu menuWithTitle:@"Màu nền" children:@[full, ready]];
}

- (void)pickColor {
    UIColorPickerViewController *p = [UIColorPickerViewController new];
    p.title = @"Màu nền";
    p.supportsAlpha = NO;
    p.selectedColor = HTTone() == HTCustomTone ? HTCustomColor() : [HTBackground(NO) resolvedColorWithTraitCollection:self.traitCollection];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

/// Đổi màu ngay khi đang kéo chọn, và chuyển sáng/tối theo màu để chữ luôn đọc được.
- (void)colorPickerViewController:(UIColorPickerViewController *)picker didSelectColor:(UIColor *)color continuously:(BOOL)continuously {
    HTSetCustomColor(color);
    BOOL dark = HTIsDarkColor(color);
    if (_dark.on != dark) {
        [_dark setOn:dark animated:YES];
        HTSetDark(dark, self.view.window);
    }
    [self applyTone];
    if (!continuously) [self rebuildPalette];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker { [self rebuildPalette]; }

- (void)applyTone {
    self.tableView.backgroundColor = HTBackground(NO);
    if (self.navigationController) HTApplyLook(self.navigationController);
    _palette.tintColor = HTAccent();
    for (UIView *v in _dim) v.tintColor = HTSecondary();
    _count.textColor = _empty.textColor = HTSecondary();
    [self.tableView reloadData];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_moreItem) [self rebuildMenu]; // lúc này mới biết máy có đảo không
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UIUserInterfaceStyle style = HTStyle() ?: UITraitCollection.currentTraitCollection.userInterfaceStyle;
    _dark.on = style == UIUserInterfaceStyleDark;
    [self rebuildPalette];
    [self applyTone];
    [_chips reload]; // nhãn có thể vừa đổi trong thẻ khách
    [self reload];
}

- (void)close { [self.navigationController dismissViewControllerAnimated:YES completion:nil]; }

- (void)rebuildMenu {
    __weak typeof(self) weakSelf = self;
    NSDate *last = [HTStore.shared lastBackup];
    UIAction *backup = [UIAction actionWithTitle:@"Sao lưu" image:[UIImage systemImageNamed:@"externaldrive.badge.plus"]
                                      identifier:nil handler:^(__kindof UIAction *a) { [weakSelf backup]; }];
    backup.subtitle = last ? [@"Lần cuối: " stringByAppendingString:HTWhen(last)] : @"Chưa sao lưu lần nào";
    UIAction *restore = [UIAction actionWithTitle:@"Khôi phục" image:[UIImage systemImageNamed:@"arrow.counterclockwise"]
                                       identifier:nil handler:^(__kindof UIAction *a) { [weakSelf chooseBackup]; }];
    UIAction *csv = [UIAction actionWithTitle:@"Xuất CSV (Excel)" image:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                   identifier:nil handler:^(__kindof UIAction *a) { [weakSelf exportCSV]; }];
    UIAction *lock = [UIAction actionWithTitle:@"Khóa bằng Face ID" image:[UIImage systemImageNamed:@"faceid"]
                                    identifier:nil handler:^(__kindof UIAction *a) {
        HTSetLockEnabled(!HTLockEnabled());
        [weakSelf rebuildMenu];
    }];
    lock.state = HTLockEnabled() ? UIMenuElementStateOn : UIMenuElementStateOff;
    NSMutableArray *places = [NSMutableArray array];
    HTButtonPlace current = HTPlace(self.view.window);
    NSArray *kinds = @[@[@"Dưới đảo", @"capsule.fill", @(HTButtonUnderIsland)], @[@"Mép phải", @"sidebar.right", @(HTButtonEdge)],
                       @[@"Nút nổi kéo tự do", @"circle.dotted", @(HTButtonFloating)]];
    for (NSArray *k in kinds) {
        HTButtonPlace place = [k[2] integerValue];
        if (place == HTButtonUnderIsland && self.view.window && !HTHasIsland(self.view.window)) continue;
        UIAction *a = [UIAction actionWithTitle:k[0] image:[UIImage systemImageNamed:k[1]] identifier:nil handler:^(__kindof UIAction *x) {
            HTSetPlace(place);
            [weakSelf rebuildMenu];
        }];
        a.state = place == current ? UIMenuElementStateOn : UIMenuElementStateOff;
        [places addObject:a];
    }
    UIMenu *where = [UIMenu menuWithTitle:@"Vị trí nút mở" image:[UIImage systemImageNamed:@"hand.tap"] identifier:nil options:0 children:places];
    UIAction *groups = [UIAction actionWithTitle:@"Ẩn nút ở nhóm chat" image:[UIImage systemImageNamed:@"person.3"]
                                      identifier:nil handler:^(__kindof UIAction *a) {
        HTSetHidesGroups(!HTHidesGroups());
        [weakSelf rebuildMenu];
    }];
    groups.state = HTHidesGroups() ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIAction *skipped = [UIAction actionWithTitle:@"Chat không phải khách" image:[UIImage systemImageNamed:@"person.crop.circle.badge.xmark"]
                                       identifier:nil handler:^(__kindof UIAction *a) {
        [weakSelf.navigationController pushViewController:[HTSkippedViewController new] animated:YES];
    }];
    NSUInteger hiddenCount = HTSkippedChats().count;
    if (hiddenCount) skipped.subtitle = [NSString stringWithFormat:@"%lu chat đang ẩn nút", (unsigned long)hiddenCount];
    UIMenu *chats = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[groups, skipped]];
    UIAction *diag = [UIAction actionWithTitle:@"Copy thông tin chẩn đoán" image:[UIImage systemImageNamed:@"stethoscope"]
                                    identifier:nil handler:^(__kindof UIAction *a) { [weakSelf copyDiagnostics]; }];
    _moreItem.menu = [UIMenu menuWithChildren:@[[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[backup, restore]], csv, lock, where, chats, diag]];
}

- (void)copyDiagnostics {
    UIPasteboard.generalPasteboard.string = [HTThread diagnosticsInScene:self.view.window.windowScene];
    HTShowError(self, @"Đã copy. Dán gửi cho người làm tweak; nội dung chỉ có tên class, không có tên khách hay tin nhắn.", nil);
}

- (void)applyFilter:(int64_t)filter {
    _filter = filter;
    [self refresh];
}

- (void)reload {
    NSError *error;
    NSArray *all = [HTStore.shared allCustomers:&error];
    if (all) _all = all;
    else HTShowError(self, @"Không đọc được danh sách khách", error);
    [self refresh];
}

- (void)refresh {
    NSString *query = HTFold([_search.searchBar.text ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]);
    int64_t filter = _filter;
    _shown = [_all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(HTCustomer *c, NSDictionary *b) {
        if (filter >= 0 && c.labelID != filter) return NO;
        if (!query.length) return YES;
        NSString *hay = HTFold([@[c.name, c.phone, c.address, c.note, c.threadTitle] componentsJoinedByString:@"\n"]);
        return [hay containsString:query];
    }]];
    _count.text = _shown.count == _all.count ? [NSString stringWithFormat:@"%lu khách", (unsigned long)_all.count]
                                             : [NSString stringWithFormat:@"%lu / %lu khách", (unsigned long)_shown.count, (unsigned long)_all.count];
    _remind.hidden = self.onPick || ![HTStore.shared backupIsDue:_all];
    _empty.text = _all.count ? @"Không có khách nào khớp" : @"Chưa có khách nào.\nBấm + để thêm khách đầu tiên.";
    self.tableView.backgroundView = _shown.count ? nil : _empty;
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController { [self refresh]; }

- (void)addFromClipboard:(BOOL)clipboard {
    HTEditViewController *edit = [[HTEditViewController alloc] initWithCustomer:[HTCustomer new]];
    if (clipboard) {
        NSString *text = UIPasteboard.generalPasteboard.string;
        if (!text.length) {
            HTShowError(self, @"Chưa có tin nhắn nào được copy, hoặc bạn chưa cho phép dán.", nil);
            return;
        }
        [edit fillFromMessage:text];
    }
    [self.navigationController pushViewController:edit animated:YES];
}

#pragma mark - Sao lưu, khôi phục

/// Hộp chờ, chặn thao tác khác. Gọi block trả về để đóng rồi làm tiếp.
- (void (^)(void (^)(void)))busy:(NSString *)title {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:@"Đừng thoát Zalo lúc này."
                                                       preferredStyle:UIAlertControllerStyleAlert];
    __block BOOL shown = NO;
    __block void (^waiting)(void) = nil;
    void (^close)(void (^)(void)) = ^(void (^then)(void)) { [a dismissViewControllerAnimated:YES completion:then]; };
    [self presentViewController:a animated:YES completion:^{
        shown = YES;
        if (waiting) close(waiting); // việc xong trước khi hộp hiện hẳn
        waiting = nil;
    }];
    return ^(void (^then)(void)) {
        if (shown) close(then);
        else waiting = then;
    };
}

- (void)backup {
    void (^finish)(void (^)(void)) = [self busy:@"Đang sao lưu…"];
    NSDate *started = [NSDate date];
    [HTStore.shared makeBackup:^(NSURL *file, NSError *error) {
        finish(^{
            if (!file) { HTShowError(self, @"Không sao lưu được", error); return; }
            NSURL *saved = [HTStore.shared keepInFilza:file];
            if (!saved) { // máy không cho ghi ra ngoài: để người dùng tự chọn chỗ lưu
                [self shareBackup:file started:started temporary:YES];
                return;
            }
            [NSFileManager.defaultManager removeItemAtURL:file error:nil];
            [HTStore.shared markBackedUp:started];
            [self rebuildMenu];
            [self refresh];
            [self showSaved:saved];
        });
    }];
}

- (void)showSaved:(NSURL *)file {
    NSNumber *size = [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil][NSFileSize];
    NSString *msg = [NSString stringWithFormat:@"%@ (%@)\n\nThư mục: %@", file.lastPathComponent,
                     [NSByteCountFormatter stringFromByteCount:size.longLongValue countStyle:NSByteCountFormatterCountStyleFile],
                     file.URLByDeletingLastPathComponent.path];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Đã sao lưu" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Mở trong Filza" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *path = [file.path stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:[@"filza://view" stringByAppendingString:path]] options:@{} completionHandler:^(BOOL ok) {
            if (!ok) HTShowError(self, @"Không mở được Filza. File vẫn đã lưu ở thư mục trên.", nil);
        }];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Gửi thêm nơi khác" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [self shareBackup:file started:nil temporary:NO];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xong" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

/// temporary: file tạm, xóa sau khi gửi. started: ghi nhận đã sao lưu nếu người dùng thật sự lưu.
- (void)shareBackup:(NSURL *)file started:(NSDate *)started temporary:(BOOL)temporary {
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    share.popoverPresentationController.barButtonItem = _moreItem;
    share.completionWithItemsHandler = ^(UIActivityType type, BOOL done, NSArray *items, NSError *e) {
        if (done && started) {
            [HTStore.shared markBackedUp:started];
            [self rebuildMenu];
            [self refresh];
        }
        if (temporary && (done || !type)) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    };
    [self presentViewController:share animated:YES completion:nil];
}

/// Có bản lưu sẵn trong máy thì cho chọn ngay, khỏi đi tìm file.
- (void)chooseBackup {
    NSArray<NSURL *> *saved = [HTStore.shared savedBackups];
    if (!saved.count) { [self pickBackup]; return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Khôi phục từ bản nào?" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSURL *file in [saved subarrayWithRange:NSMakeRange(0, MIN(saved.count, 5u))]) {
        NSDictionary *info = [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil];
        NSString *title = [NSString stringWithFormat:@"%@ · %@", HTWhen(info[NSFileModificationDate] ?: [NSDate date]),
                           [NSByteCountFormatter stringFromByteCount:[info[NSFileSize] longLongValue] countStyle:NSByteCountFormatterCountStyleFile]];
        [a addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            // Làm việc trên bản sao, để bản đã lưu luôn nguyên vẹn.
            NSURL *copy = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:file.lastPathComponent];
            NSError *error = nil;
            [NSFileManager.defaultManager removeItemAtURL:copy error:nil];
            if ([NSFileManager.defaultManager copyItemAtURL:file toURL:copy error:&error]) [self useBackup:copy];
            else HTShowError(self, @"Không đọc được file", error);
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Chọn file khác…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self pickBackup]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.barButtonItem = _moreItem;
    [self presentViewController:a animated:YES completion:nil];
}

- (void)pickBackup {
    // Đuôi .zalohtpn không đăng ký với iOS nên cho chọn mọi file, rồi tự kiểm tra bên trong.
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.firstObject) [self useBackup:urls.firstObject];
}

- (void)useBackup:(NSURL *)file {
    void (^finish)(void (^)(void)) = [self busy:@"Đang kiểm tra file…"];
    [HTStore.shared inspectBackup:file done:^(HTBackupInfo *info, NSError *error) {
        finish(^{
            if (!info) { HTShowError(self, @"Không khôi phục được", error); return; }
            NSString *msg = [NSString stringWithFormat:@"File sao lưu %@, có %ld khách và %ld ảnh.\n\nKhách còn thiếu sẽ được thêm lại. Khách trùng thì giữ bản sửa gần nhất. Không khách nào đang có bị xóa.",
                             HTWhen(info.date), (long)info.customers, (long)info.photos];
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Khôi phục từ file này?" message:msg preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
            [a addAction:[UIAlertAction actionWithTitle:@"Khôi phục" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self restore:file]; }]];
            [self presentViewController:a animated:YES completion:nil];
        });
    }];
}

- (void)restore:(NSURL *)file {
    void (^finish)(void (^)(void)) = [self busy:@"Đang khôi phục…"];
    [HTStore.shared restoreBackup:file done:^(NSInteger added, NSInteger updated, NSError *error) {
        finish(^{
            [self->_chips reload];
            [self reload];
            if (error) HTShowError(self, @"Không khôi phục được", error);
            else HTShowError(self, added + updated ? [NSString stringWithFormat:@"Đã khôi phục: thêm %ld khách, cập nhật %ld khách.", (long)added, (long)updated]
                                                   : @"Máy đã có đủ mọi khách trong file này, không cần thêm gì.", nil);
        });
    }];
}

- (void)exportCSV {
    NSError *error;
    NSURL *url = [HTStore.shared exportCSV:&error];
    if (!url) {
        HTShowError(self, @"Không xuất được file", error);
        return;
    }
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.barButtonItem = _moreItem;
    share.completionWithItemsHandler = ^(UIActivityType type, BOOL done, NSArray *items, NSError *e) {
        // type == nil nghĩa là bảng chia sẻ đã đóng hẳn; nếu không thì chờ tác vụ xong.
        if (done || !type) [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    };
    [self presentViewController:share animated:YES completion:nil];
}

#pragma mark - Bảng

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return _shown.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    HTCustomerCell *cell = [tableView dequeueReusableCellWithIdentifier:@"c" forIndexPath:indexPath];
    HTCustomer *c = _shown[indexPath.row];
    __weak typeof(self) weakSelf = self;
    cell.onChat = self.onPick ? nil : ^{ [weakSelf chatFor:c]; };
    [cell show:c];
    return cell;
}

- (void)chatFor:(HTCustomer *)c {
    if (c.threadKey.length || c.threadTitle.length) { HTOpenChat(c, self); return; }
    UIWindowScene *scene = self.view.window.windowScene;
    HTThread *thread = [HTThread currentInScene:scene];
    if (!thread) {
        HTShowError(self, @"Mở chat với khách này trong Zalo, rồi bấm nút nổi và chọn Gắn với khách đã có.", nil);
        return;
    }
    [thread loadAvatarInScene:scene];
    HTEditViewController *card = [[HTEditViewController alloc] initWithCustomer:c];
    card.thread = thread;
    card.chatAvatar = thread.avatar;
    card.phoneSource = thread;
    card.notice = [NSString stringWithFormat:@"Bấm Lưu để gắn khách này với chat đang mở: %@", thread.title];
    [self.navigationController pushViewController:card animated:YES];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    HTCustomer *c = _shown[indexPath.row];
    if (self.onPick) { self.onPick(c); return; }
    [self.navigationController pushViewController:[[HTEditViewController alloc] initWithCustomer:c] animated:YES];
}

@end
