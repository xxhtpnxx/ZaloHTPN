#import "HTUI.h"
#import "HTBackup.h"
#import "HTParser.h"
#import "HTShare.h"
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

static NSString *const kStyleKey = @"ZaloHTPN.style2";

UIUserInterfaceStyle HTStyle(void) {
    NSInteger s = [NSUserDefaults.standardUserDefaults integerForKey:kStyleKey];
    return s == UIUserInterfaceStyleLight ? s : UIUserInterfaceStyleDark;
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

/// Thẻ sửa gần nhất trong hai thẻ đã gộp: nhãn lấy theo thẻ này nên hai app hiện như nhau.
static HTCustomer *HTNewer(HTCustomer *c) {
    return c.twin && [c.twin.updatedAt compare:c.updatedAt] == NSOrderedDescending ? c.twin : c;
}

static BOOL HTPinned(HTCustomer *c) { return c.pinned || c.twin.pinned; }

/// Thẻ mang lịch hẹn sớm nhất trong hai thẻ đã gộp, nil nếu không có hẹn.
static HTCustomer *HTDueCard(HTCustomer *c) {
    if (!c.twin.dueAt) return c.dueAt ? c : nil;
    return c.dueAt && [c.dueAt compare:c.twin.dueAt] != NSOrderedDescending ? c : c.twin;
}

/// Đến hẹn trong hôm nay, hoặc đã quá hẹn.
static BOOL HTDueToday(HTCustomer *c) {
    NSDate *due = HTDueCard(c).dueAt;
    if (!due) return NO;
    NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    return due.timeIntervalSinceNow < 0 || [cal isDateInToday:due];
}

/// Một khách một khung: ảnh, tên, nhãn và giờ ở góc phải; bên dưới là nhu cầu, nút gọi và mở chat.
@interface HTMiniButton : UIButton
@end
@implementation HTMiniButton
// Nút thấp cho gọn, vùng chạm vẫn cao 44.
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event { return CGRectContainsPoint(CGRectInset(self.bounds, -3, -6), p); }
@end

@interface HTCustomerCell : UITableViewCell
@property (nonatomic, copy) void (^onChat)(void);
@property (nonatomic, copy) void (^onLabel)(int64_t labelID);
@property (nonatomic, copy) void (^onTwin)(void); // chat bên app kia của khách đã gộp
/// Danh sách gộp: ghi rõ khách bên nào, ghi chú nằm riêng một hàng.
@property (nonatomic, readonly) BOOL tagged;
- (void)show:(HTCustomer *)c date:(NSDate *)date;
@end

@implementation HTCustomerCell {
    UIView *_card;
    UIImageView *_photo, *_dot;
    UILabel *_name, *_note, *_corner;
    UIButton *_chat, *_phone, *_pick, *_other;
    UILabel *_tag, *_letter;
    CGFloat _size; // cạnh ảnh đại diện
    NSString *_number;
    NSString *_file;
}

- (UIButton *)icon:(SEL)action {
    UIButton *b = [HTMiniButton buttonWithType:UIButtonTypeSystem];
    b.layer.cornerRadius = 8;
    BOOL slim = [self.reuseIdentifier isEqualToString:@"merged"];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *w = [b.widthAnchor constraintEqualToConstant:slim ? 38 : 40];
    w.priority = 999; // nhường khi nút bị ẩn
    [NSLayoutConstraint activateConstraints:@[w, [b.heightAnchor constraintEqualToConstant:slim ? 28 : 32]]];
    return b;
}

static UIFont *HTFont(CGFloat size, UIFontWeight weight) {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:size weight:weight] maximumPointSize:size * 1.5];
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
    if ((self = [super initWithStyle:style reuseIdentifier:reuse])) {
        self.backgroundColor = UIColor.clearColor; // để lộ màu quanh khung
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _card = [UIView new];
        _card.layer.cornerRadius = 8;
        _card.layer.borderWidth = 1;
        _photo = [UIImageView new];
        _photo.clipsToBounds = YES;
        _dot = [UIImageView new];
        _name = [UILabel new];
        _name.font = HTFont(16.5, UIFontWeightSemibold);
        [_name setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [_name setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
        _corner = [UILabel new];
        _corner.font = HTFont(12, UIFontWeightRegular);
        _corner.lineBreakMode = NSLineBreakByTruncatingMiddle; // nhãn dài thì vẫn giữ giờ ở cuối
        [_corner setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        for (UILayoutConstraintAxis axis = 0; axis <= 1; axis++) {
            [_dot setContentHuggingPriority:UILayoutPriorityRequired forAxis:axis];
            [_dot setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:axis];
        }
        _note = [UILabel new];
        _note.font = HTFont(14, UIFontWeightRegular);
        _note.numberOfLines = 2;
        [_note setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
        [_note setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        UIStackView *top = [[UIStackView alloc] initWithArrangedSubviews:@[_name, _dot, _corner]];
        top.spacing = 5;
        top.alignment = UIStackViewAlignmentCenter;
        top.layoutMarginsRelativeArrangement = YES;
        top.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 0, 4, 0);
        _phone = [self icon:@selector(call)];
        _chat = [self icon:@selector(chat)];
        _tagged = [reuse isEqualToString:@"merged"];
        _size = _tagged ? 44 : 42;
        _letter = [UILabel new]; // chữ cái đầu khi chưa có ảnh
        _letter.textColor = UIColor.whiteColor;
        _letter.font = [UIFont systemFontOfSize:_size * 0.42 weight:UIFontWeightSemibold];
        _letter.translatesAutoresizingMaskIntoConstraints = NO;
        [_photo addSubview:_letter];
        _card.translatesAutoresizingMaskIntoConstraints = NO;
        UIView *c = self.contentView;
        [c addSubview:_card];
        [NSLayoutConstraint activateConstraints:@[
            [_photo.widthAnchor constraintEqualToConstant:_size],
            [_photo.heightAnchor constraintEqualToConstant:_size],
            [_letter.centerXAnchor constraintEqualToAnchor:_photo.centerXAnchor],
            [_letter.centerYAnchor constraintEqualToAnchor:_photo.centerYAnchor],
            [_card.topAnchor constraintEqualToAnchor:c.topAnchor constant:_tagged ? 3 : 4],
            [_card.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:_tagged ? -3 : -4],
            [_card.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:10],
            [_card.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-10],
        ]];
        if (_tagged) [self layoutMerged:top];
        else [self layoutCompact:top];
        _pick = [UIButton buttonWithType:UIButtonTypeCustom]; // phủ lên nhãn ở góc, chạm để đổi nhãn
        _pick.showsMenuAsPrimaryAction = YES;
        _pick.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_pick];
        [NSLayoutConstraint activateConstraints:@[
            [_corner.widthAnchor constraintLessThanOrEqualToAnchor:_card.widthAnchor multiplier:0.45],
            [_pick.leadingAnchor constraintEqualToAnchor:_dot.leadingAnchor constant:-8],
            [_pick.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor],
            [_pick.topAnchor constraintEqualToAnchor:_card.topAnchor],
            [_pick.heightAnchor constraintEqualToConstant:_tagged ? 26 : 30],
        ]];
    }
    return self;
}

/// Một app: ghi chú và nút cùng hàng.
- (void)layoutCompact:(UIView *)top {
    UIStackView *under = [[UIStackView alloc] initWithArrangedSubviews:@[_note, _phone, _chat]];
    under.alignment = UIStackViewAlignmentCenter;
    under.spacing = 7;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[top, under]];
    text.axis = UILayoutConstraintAxisVertical;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_photo, text]];
    row.spacing = 10;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [_card addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:_card.topAnchor constant:8],
        [row.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-8],
        [row.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:10],
        [row.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-10],
    ]];
}

/// Gộp hai app: ảnh có chữ Mess hoặc Zalo gắn ở mép dưới; bên phải là tên, rồi ghi chú cùng hàng với các nút.
/// Thẻ cao 62, ghi chú hai dòng thì giãn thêm. Neo thẳng từng phần vào khung.
- (void)layoutMerged:(UIView *)top {
    _tag = [UILabel new];
    _tag.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    _tag.textColor = UIColor.whiteColor;
    _tag.textAlignment = NSTextAlignmentCenter;
    _tag.clipsToBounds = YES;
    _tag.layer.cornerRadius = 9.5;
    _tag.layer.borderWidth = 2; // viền cùng màu khung để tách khỏi ảnh
    _other = [self icon:@selector(otherChat)];
    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[_phone, _chat, _other]];
    buttons.spacing = 7;
    for (UIView *v in @[_photo, top, _note, _tag, buttons]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:v];
    }
    NSLayoutConstraint * (^weak)(NSLayoutConstraint *, UILayoutPriority) = ^(NSLayoutConstraint *c, UILayoutPriority p) { c.priority = p; return c; };
    [NSLayoutConstraint activateConstraints:@[
        weak([_card.heightAnchor constraintGreaterThanOrEqualToConstant:62], 999),
        [_photo.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:9],
        [_photo.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor constant:-3],
        [top.topAnchor constraintEqualToAnchor:_card.topAnchor constant:5],
        [top.leadingAnchor constraintEqualToAnchor:_photo.trailingAnchor constant:12],
        [top.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-9],
        [_note.leadingAnchor constraintEqualToAnchor:top.leadingAnchor],
        [_note.trailingAnchor constraintEqualToAnchor:buttons.leadingAnchor constant:-8],
        [_note.centerYAnchor constraintEqualToAnchor:buttons.centerYAnchor],
        [_note.topAnchor constraintGreaterThanOrEqualToAnchor:top.bottomAnchor constant:-2],
        [buttons.topAnchor constraintGreaterThanOrEqualToAnchor:top.bottomAnchor constant:-2],
        [buttons.trailingAnchor constraintEqualToAnchor:top.trailingAnchor],
        [buttons.heightAnchor constraintEqualToConstant:28],
        // Lúc bảng đang đo chiều cao, khung có thể tạm thấp hơn nội dung; để mép dưới nhường thay vì phá các mép khác.
        weak([_note.bottomAnchor constraintLessThanOrEqualToAnchor:_card.bottomAnchor constant:-7], 999),
        weak([buttons.bottomAnchor constraintLessThanOrEqualToAnchor:_card.bottomAnchor constant:-7], 999),
        weak([buttons.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-7], 700), // ghi chú một dòng: nút sát đáy
        weak([buttons.widthAnchor constraintEqualToConstant:0], 2),                              // không có nút nào thì nhường chỗ cho ghi chú
        [_tag.centerXAnchor constraintEqualToAnchor:_photo.centerXAnchor],
        [_tag.centerYAnchor constraintEqualToAnchor:_photo.bottomAnchor constant:-2],
        [_tag.widthAnchor constraintEqualToConstant:46],
        [_tag.heightAnchor constraintEqualToConstant:19],
    ]];
    [_note setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    [super setHighlighted:highlighted animated:animated];
    _card.backgroundColor = HTFrameInk(highlighted ? HTInkPressed : HTInkFill);
}

- (void)call { HTCall(_number); }

- (void)chat { if (self.onChat) self.onChat(); }

- (void)otherChat { if (self.onTwin) self.onTwin(); }

- (void)show:(HTCustomer *)c date:(NSDate *)date {
    _card.backgroundColor = HTFrameInk(HTInkFill);
    _card.layer.borderColor = HTFrameInk(HTInkBorder).CGColor;
    _photo.backgroundColor = HTFrameInk(HTInkPhoto);
    _name.textColor = HTFrameInk(HTInkName);
    _corner.textColor = _photo.tintColor = HTFrameInk(HTInkDetail);
    HTCustomer *newer = HTNewer(c), *twin = c.twin;
    HTLabel *label = newer.foreignLabel ?: [HTStore.shared labelWithID:newer.labelID];
    int64_t current = newer.foreignLabel ? newer.labelID : label.rowID;
    _dot.image = [[UIImage systemImageNamed:@"circle.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:7]]
        imageWithTintColor:HTColor(label.rgb) renderingMode:UIImageRenderingModeAlwaysOriginal];
    // Đặt kèm phông và màu trong chữ để không bị kiểu chữ chung của app chủ đè lên.
    NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:c.name.length ? c.name : c.phone
        attributes:@{NSFontAttributeName: HTFont(_tagged ? 16 : 16.5, UIFontWeightSemibold), NSForegroundColorAttributeName: HTFrameInk(HTInkName)}];
    if (HTPinned(c)) {
        UIImage *pin = [[UIImage systemImageNamed:@"pin.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11]]
            imageWithTintColor:HTColor(0xE8820C) renderingMode:UIImageRenderingModeAlwaysOriginal];
        [title insertAttributedString:[[NSAttributedString alloc] initWithString:@" "] atIndex:0];
        [title insertAttributedString:[NSAttributedString attributedStringWithAttachment:[NSTextAttachment textAttachmentWithImage:pin]] atIndex:0];
    }
    _name.attributedText = title;
    _name.lineBreakMode = NSLineBreakByTruncatingTail;
    _corner.text = [NSString stringWithFormat:@"%@ · %@", label.name, HTShortWhen(date)];

    _pick.hidden = !self.onLabel;
    _pick.accessibilityLabel = [@"Đổi nhãn, đang là " stringByAppendingString:label.name];
    if (self.onLabel) {
        NSMutableArray *items = [NSMutableArray array];
        void (^onLabel)(int64_t) = self.onLabel;
        for (HTLabel *l in HTStore.shared.labels) {
            int64_t rowID = l.rowID;
            UIAction *a = [UIAction actionWithTitle:l.name image:HTDot(l.rgb) identifier:nil handler:^(__kindof UIAction *x) { onLabel(rowID); }];
            a.state = rowID == current ? UIMenuElementStateOn : UIMenuElementStateOff;
            [items addObject:a];
        }
        _pick.menu = [UIMenu menuWithTitle:@"Chuyển sang nhãn" children:items];
    }

    // Nhu cầu trong ghi chú; chưa ghi thì hiện địa chỉ, rồi tới SĐT.
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *note = [[c.note stringByTrimmingCharactersInSet:space] stringByReplacingOccurrencesOfString:@"\n" withString:@" · "];
    // Khách đã gộp: ghép ghi chú của hai thẻ nếu khác nhau.
    NSString *more = [[twin.note ?: @"" stringByTrimmingCharactersInSet:space] stringByReplacingOccurrencesOfString:@"\n" withString:@" · "];
    if (more.length && !note.length) note = more;
    else if (more.length && ![HTFold(note) containsString:HTFold(more)]) note = [NSString stringWithFormat:@"%@ · %@", note, more];
    NSString *other = c.address.length ? [c.address stringByReplacingOccurrencesOfString:@"\n" withString:@", "] : c.name.length ? c.phone : @"";
    NSString *shown = note.length ? note : other.length ? other : @"Chưa ghi nhu cầu";
    NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:shown
        attributes:@{NSFontAttributeName: HTFont(14, UIFontWeightRegular), NSForegroundColorAttributeName: HTFrameInk(note.length ? HTInkNote : HTInkDetail)}];
    HTCustomer *dueCard = HTDueCard(c);
    if (dueCard) { // lịch hẹn đứng trước ghi chú: cam, quá giờ thì đỏ
        BOOL dark = HTIsDarkColor(HTFrameInk(HTInkFill)), late = dueCard.dueAt.timeIntervalSinceNow < 0;
        uint32_t color = late ? (dark ? 0xFF8A80 : 0xB3261E) : dark ? 0xFFB45A : 0x9A5200;
        NSString *when = [NSString stringWithFormat:@"%@%@%@\n", HTDueWhen(dueCard.dueAt), dueCard.dueText.length ? @" · " : @"", dueCard.dueText];
        [line insertAttributedString:[[NSAttributedString alloc] initWithString:when
            attributes:@{NSFontAttributeName: HTFont(13, UIFontWeightSemibold), NSForegroundColorAttributeName: HTColor(color)}] atIndex:0];
    }
    _note.attributedText = line;
    _note.lineBreakMode = NSLineBreakByTruncatingTail;

    BOOL linked = c.threadKey.length || c.threadTitle.length;
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:14.5 weight:UIImageSymbolWeightSemibold];
    [_chat setImage:[UIImage systemImageNamed:linked ? @"message" : @"link" withConfiguration:size] forState:UIControlStateNormal];
    _chat.tintColor = HTFrameInk(linked ? HTInkChat : HTInkDetail);
    _chat.backgroundColor = HTFrameInk(linked ? HTInkChatFill : HTInkPhoto);
    _phone.backgroundColor = HTFrameInk(HTInkCallFill);
    _chat.accessibilityLabel = linked ? @"Mở chat" : @"Gắn chat";
    _chat.hidden = !self.onChat;
    NSString *number = c.phone.length ? c.phone : twin.phone ?: @"";
    _number = number;
    [_phone setImage:[UIImage systemImageNamed:@"phone" withConfiguration:size] forState:UIControlStateNormal];
    _phone.tintColor = HTFrameInk(HTInkCall);
    _phone.hidden = !number.length || !self.onChat;
    _phone.accessibilityLabel = [@"Gọi " stringByAppendingString:number];

    if (_tagged) {
        BOOL zalo = HTIsZalo != (c.foreignLabel != nil);
        UIColor *brand = HTColor(zalo ? 0x0B63E5 : 0x7A35E0);
        _tag.text = zalo ? @"Zalo" : @"Mess";
        _tag.backgroundColor = brand;
        _tag.layer.borderColor = HTFrameInk(HTInkFill).CGColor;
        _phone.backgroundColor = HTColor(0x23794A);
        _phone.tintColor = UIColor.whiteColor;
        if (linked) { _chat.backgroundColor = brand; _chat.tintColor = UIColor.whiteColor; }
        if (c.foreignLabel && !linked) _chat.hidden = YES;
        _name.accessibilityLabel = [NSString stringWithFormat:@"%@, khách %@", c.name.length ? c.name : c.phone, twin ? @"cả Messenger và Zalo" : zalo ? @"Zalo" : @"Messenger"];
        _other.hidden = !twin.threadTitle.length;
        if (twin) {
            _tag.text = @"Cả hai";
            _tag.backgroundColor = HTColor(0x3E4654);
            [_other setImage:[UIImage systemImageNamed:@"message" withConfiguration:size] forState:UIControlStateNormal];
            _other.backgroundColor = HTColor(zalo ? 0x7A35E0 : 0x0B63E5);
            _other.tintColor = UIColor.whiteColor;
            _other.accessibilityLabel = [@"Mở chat " stringByAppendingString:HTOtherApp];
            _chat.accessibilityLabel = [@"Mở chat " stringByAppendingString:HTIsZalo ? @"Zalo" : @"Messenger"];
        }
    } else _name.accessibilityLabel = nil;

    // Ưu tiên ảnh đại diện (tròn); chưa có thì dùng ảnh đầu tiên trong thẻ (bo góc).
    NSString *avatar = c.avatar.length ? c.avatar : twin.avatar ?: @"";
    _file = avatar.length ? avatar : c.photos.firstObject;
    _photo.layer.cornerRadius = avatar.length || !_file ? _size / 2 : 9;
    _photo.image = nil;
    // Trong lúc chờ ảnh, hoặc chưa có ảnh: chữ cái đầu của tên trên nền màu, mỗi tên một màu cố định.
    static const uint32_t shades[] = {0x3F6E9E, 0x8A5A9C, 0x2F7D6B, 0xA5593B, 0x5B6B2F, 0x9A4560};
    NSString *who = c.name.length ? c.name : c.phone, *last = [[who stringByTrimmingCharactersInSet:space] componentsSeparatedByString:@" "].lastObject;
    unsigned sum = 0;
    for (NSUInteger i = 0; i < who.length; i++) sum += [who characterAtIndex:i];
    _letter.text = last.length ? [last substringWithRange:[last rangeOfComposedCharacterSequenceAtIndex:0]].uppercaseString : @"";
    _letter.hidden = NO;
    _photo.backgroundColor = HTColor(shades[sum % 6]);
    if (!_file) return;
    NSString *file = _file;
    __weak typeof(self) weakSelf = self;
    HTPhotoLoad(file, 260, ^(UIImage *image) {
        typeof(self) me = weakSelf;
        if (!image || !me || ![me->_file isEqualToString:file]) return;
        me->_photo.contentMode = UIViewContentModeScaleAspectFill; // phủ kín, cắt giữa, không kéo giãn
        me->_letter.hidden = YES;
        me->_photo.backgroundColor = HTFrameInk(HTInkPhoto);
        me->_photo.image = image;
    });
}

@end

#pragma mark - Lọc theo thời gian

typedef NS_ENUM(NSInteger, HTPeriod) { HTPeriodAll = 0, HTPeriodWeek1, HTPeriodWeek2, HTPeriodWeek3, HTPeriodWeek4, HTPeriodMonth, HTPeriod3, HTPeriod6, HTPeriod9, HTPeriod12 };

/// Khoảng ngày [từ, đến). Tuần 1 đến 4 là các ngày 1–7, 8–14, 15–21, 22–hết của tháng này; 3 tháng trở lên tính lùi từ hôm nay.
static void HTPeriodRange(HTPeriod p, NSDate **from, NSDate **to) {
    NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    NSDate *now = [NSDate date];
    if (p >= HTPeriod3) {
        *from = [cal dateByAddingUnit:NSCalendarUnitMonth value:-3 * (p - HTPeriod3 + 1) toDate:[cal startOfDayForDate:now] options:0];
        *to = NSDate.distantFuture;
        return;
    }
    NSDate *first = [cal dateFromComponents:[cal components:NSCalendarUnitYear | NSCalendarUnitMonth fromDate:now]];
    NSDate *next = [cal dateByAddingUnit:NSCalendarUnitMonth value:1 toDate:first options:0];
    BOOL week = p < HTPeriodMonth;
    *from = week ? [cal dateByAddingUnit:NSCalendarUnitDay value:7 * (p - 1) toDate:first options:0] : first;
    *to = week && p < HTPeriodWeek4 ? [cal dateByAddingUnit:NSCalendarUnitDay value:7 toDate:*from options:0] : next;
}

static NSString *HTPeriodName(HTPeriod p) {
    if (p == HTPeriodAll) return @"Mọi lúc";
    if (p < HTPeriodMonth) return [NSString stringWithFormat:@"Tuần %ld", (long)p];
    if (p == HTPeriodMonth) return @"Tháng này";
    return [NSString stringWithFormat:@"%ld tháng", (long)(3 * (p - HTPeriod3 + 1))];
}

/// "22/12 – 31/12", hoặc "từ 29/09/2026".
static NSString *HTPeriodDetail(HTPeriod p) {
    NSDate *from, *to;
    HTPeriodRange(p, &from, &to);
    NSDateFormatter *df = [NSDateFormatter new];
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    df.dateFormat = p >= HTPeriod3 ? @"dd/MM/yyyy" : @"dd/MM";
    if (p >= HTPeriod3) return [@"Từ " stringByAppendingString:[df stringFromDate:from]];
    return [NSString stringWithFormat:@"%@ – %@", [df stringFromDate:from], [df stringFromDate:[to dateByAddingTimeInterval:-3600]]];
}

#pragma mark - Danh sách

@interface HTListViewController () <UISearchResultsUpdating, UIDocumentPickerDelegate, UIColorPickerViewControllerDelegate>
@end

@implementation HTListViewController {
    NSArray<HTCustomer *> *_all;
    NSArray<HTCustomer *> *_mine; // chỉ của app này
    BOOL _merged;                 // đang gộp với app kia
    NSArray<NSArray<HTCustomer *> *> *_asks; // các cặp trùng SĐT chờ hỏi
    UIButton *_dup, *_today; // hai dòng nhắc dưới hàng nút: trùng SĐT, đến hẹn
    NSUInteger _dueCount;
    BOOL _onlyDue;           // chỉ xem khách đến hẹn hôm nay
    UISegmentedControl *_source;  // Cả hai, Mess, Zalo
    NSArray<HTCustomer *> *_shown;
    int64_t _filter; // -1 = tất cả
    UISearchController *_search;
    UIBarButtonItem *_moreItem;
    HTChipBar *_chips;
    UIButton *_when;      // khoảng thời gian đang lọc
    HTPeriod _period;
    BOOL _byEdit;         // lọc theo ngày sửa thay vì ngày lưu
    NSInteger _picking;   // bảng màu đang mở cho: 0 phần trên, 1 nền quanh khung, 2 khung khách
    UIView *_top, *_topMore, *_edge; // _edge nằm trong khung cắt để hai góc bo liền với nền bên dưới
    UIButton *_add;
    UIView *_clip;
    UIButton *_dark;
    UIButton *_palette;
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
    _search.searchBar.searchTextField.layer.cornerRadius = 8;
    _search.searchBar.searchTextField.clipsToBounds = YES;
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

    _chips = [[HTChipBar alloc] initWithFrame:CGRectMake(0, 0, 320, 100)];
    _chips.host = self;
    _chips.showsAll = YES;
    _chips.selectedID = _filter;
    _chips.onPick = ^(int64_t labelID) { [weakSelf applyFilter:labelID]; };
    _chips.onChange = ^{ [weakSelf reload]; };
    // Vừa từ app kia quay lại thì đọc bản mới nhất.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(cameBack) name:UIApplicationDidBecomeActiveNotification object:nil];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.tableHeaderView = [self header];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.tableView registerClass:HTCustomerCell.class forCellReuseIdentifier:@"c"];
    [self.tableView registerClass:HTCustomerCell.class forCellReuseIdentifier:@"merged"];
    self.tableView.rowHeight = UITableViewAutomaticDimension; // app chủ có thể đã đổi mặc định
    self.tableView.estimatedRowHeight = 70;

    _empty = [UILabel new];
    _empty.numberOfLines = 0;
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.textColor = UIColor.secondaryLabelColor;
    _empty.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
}

/// Ô vuông cùng kiểu với lưới nhãn.
- (UIButton *)box:(NSString *)title symbol:(NSString *)symbol {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [self style:b title:title symbol:symbol on:NO];
    return b;
}

- (void)style:(UIButton *)b title:(NSString *)title symbol:(NSString *)symbol on:(BOOL)on {
    UIButtonConfiguration *cfg = on ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.grayButtonConfiguration;
    if (title.length) cfg.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]}];
    cfg.titleLineBreakMode = NSLineBreakByTruncatingTail;
    cfg.image = [UIImage systemImageNamed:symbol];
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:title.length ? 13 : 16];
    cfg.imagePadding = 6;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    cfg.background.cornerRadius = 8;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(4, 5, 4, 5);
    cfg.baseForegroundColor = on ? UIColor.whiteColor : UIColor.labelColor;
    if (on) cfg.baseBackgroundColor = HTColor(0x1769D6);
    b.configuration = cfg;
}

/// Lưới nhãn; hàng lọc thời gian, thêm nhãn, màu và sáng tối; cuối cùng là mép bo của phần danh sách.
- (UIView *)header {
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 160)];
    _top = box;
    // Kéo danh sách xuống quá đầu thì vẫn thấy màu phần trên.
    _topMore = [[UIView alloc] initWithFrame:CGRectMake(0, -1000, 320, 1000)];
    _topMore.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [box addSubview:_topMore];
    _clip = [UIView new];
    _clip.clipsToBounds = YES;
    _edge = [UIView new];
    _edge.layer.cornerRadius = 8;
    [_clip addSubview:_edge];
    [box addSubview:_clip];
    [box addSubview:_chips];

    __weak typeof(self) weakSelf = self;
    _when = [self box:@"Mọi lúc" symbol:@"calendar"];
    _when.showsMenuAsPrimaryAction = YES;
    _add = [self box:@"Thêm nhãn" symbol:@"tag"];
    [_add addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
        typeof(self) me = weakSelf;
        if (me) [me->_chips addLabel];
    }] forControlEvents:UIControlEventTouchUpInside];
    _palette = [self box:@"" symbol:@"paintpalette"];
    _palette.accessibilityLabel = @"Chọn màu";
    _palette.showsMenuAsPrimaryAction = YES;
    _dark = [self box:@"" symbol:@"moon.fill"];
    [_dark addTarget:self action:@selector(toggleDark) forControlEvents:UIControlEventTouchUpInside];
    for (UIView *v in @[_when, _add, _palette, _dark]) [box addSubview:v];
    _source = [[UISegmentedControl alloc] initWithItems:@[@"Cả hai", @"Mess", @"Zalo"]];
    _source.selectedSegmentIndex = 0;
    _dup = [UIButton buttonWithType:UIButtonTypeSystem];
    _dup.hidden = YES;
    [_dup addTarget:self action:@selector(askNext) forControlEvents:UIControlEventTouchUpInside];
    [box addSubview:_dup];
    _today = [UIButton buttonWithType:UIButtonTypeSystem];
    _today.hidden = YES;
    [_today addTarget:self action:@selector(toggleToday) forControlEvents:UIControlEventTouchUpInside];
    [box addSubview:_today];
    _source.hidden = YES;
    NSDictionary *font = @{NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]};
    [_source setTitleTextAttributes:font forState:UIControlStateNormal];
    [_source addTarget:self action:@selector(pickSource) forControlEvents:UIControlEventValueChanged];
    [box addSubview:_source];
    return box;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutHeader];
}

/// Chiều cao phần đầu đổi theo số nhãn.
- (void)layoutHeader {
    CGFloat w = self.tableView.bounds.size.width, grid = _chips.gridHeight;
    if (!_when || w < 100) return;
    CGFloat first = _merged ? 46 : 0, extra = (_asks.count ? 46 : 0) + (_dueCount ? 46 : 0), height = first + grid + 38 + extra + 12 + 8;
    _dup.hidden = !_asks.count;
    _today.hidden = !_dueCount;
    _today.frame = CGRectMake(10, first + grid + 46, w - 20, 38);
    _dup.frame = CGRectMake(10, first + grid + (_dueCount ? 92 : 46), w - 20, 38);
    _source.hidden = !_merged;
    _source.frame = CGRectMake(10, 2, w - 20, 36);
    BOOL changed = fabs(_top.frame.size.height - height) > 0.5 || fabs(_top.frame.size.width - w) > 0.5;
    if (changed) _top.frame = CGRectMake(0, 0, w, height);
    _chips.frame = CGRectMake(0, first, w, grid);
    // Lưới nhãn còn ô trống thì "Thêm nhãn" nằm ở đó, hàng này chia ba cho ba nút còn lại.
    CGFloat column = floor((w - 36) / 3), y = first + grid;
    CGRect (^at)(CGFloat, CGFloat) = ^(CGFloat x, CGFloat width) { return CGRectMake(10 + x, y, width, 38); };
    BOOL moved = _chips.hasAddSlot;
    _add.hidden = moved;
    _when.frame = at(0, column);
    _add.frame = at(column + 8, column);
    CGFloat half = floor((column - 8) / 2);
    _palette.frame = moved ? at(column + 8, column) : at(2 * (column + 8), half);
    _dark.frame = moved ? at(2 * (column + 8), column) : at(2 * (column + 8) + column - half, half);
    _clip.frame = CGRectMake(0, height - 8, w, 8);
    _edge.frame = CGRectMake(0, 0, w, 40);
    if (changed) self.tableView.tableHeaderView = _top; // gán lại để bảng nhận chiều cao mới
}

/// Nút mặt trăng hoặc mặt trời theo chế độ đang dùng.
- (void)showDark {
    BOOL dark = HTStyle() == UIUserInterfaceStyleDark;
    [self style:_dark title:@"" symbol:dark ? @"moon.fill" : @"sun.max.fill" on:NO];
    _dark.accessibilityLabel = dark ? @"Đang tối, chạm để chuyển sáng" : @"Đang sáng, chạm để chuyển tối";
}

- (void)toggleDark {
    HTSetDark(HTStyle() != UIUserInterfaceStyleDark, self.view.window);
    [self showDark];
    [self applyTone];
    [self rebuildPalette];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.userInterfaceStyle != self.traitCollection.userInterfaceStyle && _edge) [self applyTone];
}

#pragma mark - Lọc thời gian

- (void)rebuildWhen {
    __weak typeof(self) weakSelf = self;
    UIAction * (^option)(HTPeriod) = ^(HTPeriod p) {
        UIAction *a = [UIAction actionWithTitle:p == HTPeriodAll ? @"Mọi lúc" : p >= HTPeriod3 ? [HTPeriodName(p) stringByAppendingString:@" gần đây"] : HTPeriodName(p)
                                          image:nil identifier:nil handler:^(__kindof UIAction *x) { [weakSelf setPeriod:p]; }];
        if (p != HTPeriodAll) a.subtitle = HTPeriodDetail(p);
        a.state = p == self->_period ? UIMenuElementStateOn : UIMenuElementStateOff;
        return a;
    };
    NSMutableArray *month = [NSMutableArray array], *longer = [NSMutableArray array];
    for (HTPeriod p = HTPeriodWeek1; p <= HTPeriodMonth; p++) [month addObject:option(p)];
    for (HTPeriod p = HTPeriod3; p <= HTPeriod12; p++) [longer addObject:option(p)];
    UIAction * (^basis)(NSString *, BOOL) = ^(NSString *title, BOOL edit) {
        UIAction *a = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:edit ? @"pencil" : @"tray.and.arrow.down"] identifier:nil
                                        handler:^(__kindof UIAction *x) { [weakSelf setByEdit:edit]; }];
        a.state = edit == self->_byEdit ? UIMenuElementStateOn : UIMenuElementStateOff;
        return a;
    };
    UIMenu * (^group)(NSString *, NSArray *) = ^(NSString *title, NSArray *items) {
        return [UIMenu menuWithTitle:title image:nil identifier:nil options:UIMenuOptionsDisplayInline children:items];
    };
    _when.menu = [UIMenu menuWithTitle:@"" children:@[
        option(HTPeriodAll), group(@"Tháng này", month), group(@"Dài hơn", longer),
        group(@"Lọc theo", @[basis(@"Ngày lưu", NO), basis(@"Ngày sửa gần nhất", YES)]),
    ]];

    [self style:_when title:HTPeriodName(_period) symbol:@"calendar" on:_period != HTPeriodAll];
    _when.accessibilityLabel = [@"Thời gian: " stringByAppendingString:HTPeriodName(_period)];
    _when.accessibilityHint = @"Chọn khoảng thời gian";
}

- (void)setPeriod:(HTPeriod)period {
    _onlyDue = NO;
    _period = period;
    [self refresh];
}

- (void)setByEdit:(BOOL)byEdit {
    _byEdit = byEdit;
    [self refresh];
}

- (NSDate *)dateOf:(HTCustomer *)c {
    if (_byEdit) return HTNewer(c).updatedAt;
    return c.twin ? [c.createdAt earlierDate:c.twin.createdAt] : c.createdAt; // đã gộp: lần đầu được lưu
}

- (void)rebuildPalette {
    __weak typeof(self) weakSelf = self;
    UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:HTStyle()];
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
    UIMenu *top = [UIMenu menuWithTitle:@"Phần trên và thẻ khách" image:[UIImage systemImageNamed:@"rectangle.topthird.inset.filled"] identifier:nil options:0 children:@[full, ready]];

    NSMutableArray *gaps = [NSMutableArray array];
    for (NSInteger i = 0; i < HTGapCount; i++) {
        UIAction *a = [UIAction actionWithTitle:HTGapName(i) image:HTSwatch([HTGapColor(i) resolvedColorWithTraitCollection:traits]) identifier:nil
                                        handler:^(__kindof UIAction *x) {
            HTSetGap(i);
            [weakSelf applyTone];
            [weakSelf rebuildPalette];
        }];
        a.state = i == HTGap() ? UIMenuElementStateOn : UIMenuElementStateOff;
        [gaps addObject:a];
    }
    UIAction *own = [UIAction actionWithTitle:@"Bảng màu đầy đủ…" image:HTGap() == HTCustomGap ? HTSwatch(HTGapColor(HTCustomGap)) : [UIImage systemImageNamed:@"eyedropper"]
                                   identifier:nil handler:^(__kindof UIAction *x) { [weakSelf pickGap]; }];
    own.state = HTGap() == HTCustomGap ? UIMenuElementStateOn : UIMenuElementStateOff;
    [gaps addObject:own];
    UIMenu *around = [UIMenu menuWithTitle:@"Nền quanh khung" image:HTSwatch([HTGapColor(HTGap()) resolvedColorWithTraitCollection:traits]) identifier:nil options:0 children:gaps];

    NSMutableArray *frames = [NSMutableArray array];
    for (NSInteger i = 0; i < HTFrameCount; i++) {
        UIAction *a = [UIAction actionWithTitle:HTFrameName(i) image:i == HTAutoFrame ? [UIImage systemImageNamed:@"circle.lefthalf.filled"] : HTSwatch(HTFrameColor(i))
                                     identifier:nil handler:^(__kindof UIAction *x) {
            HTSetFrame(i);
            [weakSelf applyTone];
            [weakSelf rebuildPalette];
        }];
        a.state = i == HTFrame() ? UIMenuElementStateOn : UIMenuElementStateOff;
        [frames addObject:a];
    }
    UIAction *any = [UIAction actionWithTitle:@"Bảng màu đầy đủ…" image:HTFrame() == HTCustomFrame ? HTSwatch(HTFrameColor(HTCustomFrame)) : [UIImage systemImageNamed:@"eyedropper"]
                                   identifier:nil handler:^(__kindof UIAction *x) { [weakSelf pickFrame]; }];
    any.state = HTFrame() == HTCustomFrame ? UIMenuElementStateOn : UIMenuElementStateOff;
    [frames addObject:any];
    UIMenu *card = [UIMenu menuWithTitle:@"Màu khung khách" image:HTSwatch(HTFrameColor(HTFrame())) identifier:nil options:0 children:frames];
    NSMutableArray *presets = [NSMutableArray array];
    for (NSInteger i = 0; i < HTPresetCount; i++)
        [presets addObject:[UIAction actionWithTitle:HTPresetName(i) image:HTPresetSwatch(i) identifier:nil handler:^(__kindof UIAction *x) {
            HTApplyPreset(i, weakSelf.view.window);
            [weakSelf showDark];
            [weakSelf applyTone];
            [weakSelf rebuildPalette];
        }]];
    UIMenu *ready1 = [UIMenu menuWithTitle:@"Bộ màu có sẵn" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:presets];
    UIMenu *own1 = [UIMenu menuWithTitle:@"Tự phối" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[card, around, top]];
    _palette.menu = [UIMenu menuWithTitle:@"" children:@[ready1, own1]];
}

- (void)pickFrame {
    UIColorPickerViewController *p = [UIColorPickerViewController new];
    p.title = @"Màu khung khách";
    p.supportsAlpha = NO;
    p.selectedColor = HTFrameColor(HTFrame());
    p.delegate = self;
    _picking = 2;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)pickGap {
    UIColorPickerViewController *p = [UIColorPickerViewController new];
    p.title = @"Nền quanh khung khách";
    p.supportsAlpha = NO;
    p.selectedColor = [HTGapColor(HTGap()) resolvedColorWithTraitCollection:self.traitCollection];
    p.delegate = self;
    _picking = 1;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)pickColor {
    UIColorPickerViewController *p = [UIColorPickerViewController new];
    p.title = @"Màu nền";
    _picking = 0;
    p.supportsAlpha = NO;
    p.selectedColor = HTTone() == HTCustomTone ? HTCustomColor() : [HTBackground(NO) resolvedColorWithTraitCollection:self.traitCollection];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

/// Đổi màu ngay khi đang kéo chọn, và chuyển sáng/tối theo màu để chữ luôn đọc được.
- (void)colorPickerViewController:(UIColorPickerViewController *)picker didSelectColor:(UIColor *)color continuously:(BOOL)continuously {
    if (_picking) {
        if (_picking == 1) HTSetCustomGap(color);
        else HTSetCustomFrame(color);
        [self applyTone];
        return;
    }
    HTSetCustomColor(color);
    BOOL dark = HTIsDarkColor(color);
    if ((HTStyle() == UIUserInterfaceStyleDark) != dark) {
        HTSetDark(dark, self.view.window);
        [self showDark];
    }
    [self applyTone];
    if (!continuously) [self rebuildPalette];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker { [self rebuildPalette]; }

- (void)applyTone {
    UIColor *gap = HTGapColor(HTGap());
    self.tableView.backgroundColor = _edge.backgroundColor = gap;
    _top.backgroundColor = _topMore.backgroundColor = HTBackground(NO);
    if (self.navigationController) HTApplyLook(self.navigationController);
    _palette.tintColor = HTAccent();
    _empty.textColor = [UIColor colorWithWhite:HTIsDarkColor([gap resolvedColorWithTraitCollection:self.traitCollection]) ? 1 : 0 alpha:0.72];
    [self.tableView reloadData];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_moreItem) [self rebuildMenu]; // lúc này mới biết máy có đảo không
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self showDark];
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
    backup.subtitle = [HTStore.shared backupIsDue:_mine ?: @[]] ? @"Nên sao lưu lại" : last ? [@"Lần cuối: " stringByAppendingString:HTWhen(last)] : @"Chưa sao lưu lần nào";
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
    UIAction *share = [UIAction actionWithTitle:[@"Xem chung với " stringByAppendingString:HTOtherApp] image:[UIImage systemImageNamed:@"rectangle.stack.person.crop"]
                                     identifier:nil handler:^(__kindof UIAction *a) {
        HTSetSharing(!HTSharing());
        [weakSelf rebuildMenu];
        [weakSelf reload];
    }];
    share.state = HTSharing() ? UIMenuElementStateOn : UIMenuElementStateOff;
    if (HTSharing() && !HTShareOther()) share.subtitle = [NSString stringWithFormat:@"Mở %@ bản mới một lần để có danh sách", HTOtherApp];
    UIMenu *chats = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[share, groups, skipped]];
    UIAction *diag = [UIAction actionWithTitle:@"Copy thông tin chẩn đoán" image:[UIImage systemImageNamed:@"stethoscope"]
                                    identifier:nil handler:^(__kindof UIAction *a) { [weakSelf copyDiagnostics]; }];
    _moreItem.menu = [UIMenu menuWithChildren:@[[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[backup, restore]], csv, lock, where, chats, diag]];
}

- (void)copyDiagnostics {
    UIPasteboard.generalPasteboard.string = [[HTThread diagnosticsInScene:self.view.window.windowScene] stringByAppendingFormat:@"\n%@", HTShareLog()];
    HTShowError(self, @"Đã copy. Dán gửi cho người làm tweak; nội dung chỉ có tên class, không có tên khách hay tin nhắn.", nil);
}

- (void)applyFilter:(int64_t)filter {
    _onlyDue = NO;
    _filter = filter;
    [self refresh];
}

- (void)cameBack { if (self.viewIfLoaded.window && !self.presentedViewController) [self reload]; }

- (void)banner:(UIButton *)b title:(NSString *)title symbol:(NSString *)symbol rgb:(uint32_t)rgb {
    UIButtonConfiguration *cfg = UIButtonConfiguration.filledButtonConfiguration;
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]}];
    cfg.image = [UIImage systemImageNamed:symbol];
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:13];
    cfg.imagePadding = 7;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    cfg.background.cornerRadius = 8;
    cfg.baseBackgroundColor = HTColor(rgb);
    cfg.baseForegroundColor = UIColor.whiteColor;
    b.configuration = cfg;
}

- (void)pickSource {
    _onlyDue = NO;
    [self refresh];
}

- (void)toggleToday {
    _onlyDue = !_onlyDue;
    [self refresh];
}

- (void)reload {
    NSError *error;
    NSArray *all = [HTStore.shared allCustomers:&error];
    if (all) _mine = all;
    else HTShowError(self, @"Không đọc được danh sách khách", error);
    NSArray *other = self.onPick ? nil : HTShareOther();
    _merged = other != nil;
    _asks = other ? HTSharePairs(_mine ?: @[], other) : nil;
    // Khách đã gộp chỉ hiện một thẻ, thẻ của app này.
    NSMutableArray *rest = [NSMutableArray arrayWithArray:other ?: @[]];
    for (HTCustomer *c in _mine) if (c.twin) [rest removeObjectIdenticalTo:c.twin];
    _all = rest.count ? [_mine ?: @[] arrayByAddingObjectsFromArray:rest] : _mine;
    if (_asks.count) {
        [self banner:_dup title:[NSString stringWithFormat:@"%lu cặp trùng SĐT, chạm để xem", (unsigned long)_asks.count] symbol:@"person.2.fill" rgb:0xA85800];
    }
    HTShareExport();
    [self refresh];
}

- (void)refresh {
    NSString *query = HTFold([_search.searchBar.text ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]);
    int64_t filter = _filter;
    NSDate *from = NSDate.distantPast, *to = NSDate.distantFuture;
    if (_period != HTPeriodAll) HTPeriodRange(_period, &from, &to);
    NSMutableDictionary<NSNumber *, NSNumber *> *counts = [NSMutableDictionary dictionary]; // -1 = đang theo
    NSInteger source = _merged ? _source.selectedSegmentIndex : 0;
    __block struct { NSInteger n[2], both; } apps = {{0, 0}, 0};
    _dueCount = 0;
    if (!self.onPick) for (HTCustomer *c in _all) _dueCount += HTDueToday(c);
    if (!_dueCount) _onlyDue = NO;
    BOOL onlyDue = _onlyDue;
    if (_dueCount) [self banner:_today title:onlyDue ? @"Đang xem khách đến hẹn, chạm để xem tất cả" : [NSString stringWithFormat:@"Hôm nay cần liên hệ %lu khách", (unsigned long)_dueCount]
                         symbol:onlyDue ? @"xmark" : @"bell.fill" rgb:0xA8322A];
    // Đang theo: bỏ khách đã chốt. Khi tìm kiếm hoặc chọn khách để gắn chat thì vẫn hiện đủ.
    BOOL everyone = query.length || self.onPick;
    _shown = [_all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(HTCustomer *c, NSDictionary *b) {
        if (onlyDue) return HTDueToday(c); // xem lịch hẹn thì bỏ qua các bộ lọc khác
        NSDate *date = [self dateOf:c];
        if ([date compare:from] == NSOrderedAscending || [date compare:to] != NSOrderedAscending) return NO;
        int64_t label = HTNewer(c).labelID;
        BOOL both = c.twin != nil, hidden = HTLabelHidden(label), zalo = HTIsZalo != (c.foreignLabel != nil);
        if (!hidden) { apps.n[zalo]++; if (both) { apps.n[!zalo]++; apps.both++; } }
        if (source && !both && zalo != (source == 2)) return NO;
        counts[@(label)] = @(counts[@(label)].integerValue + 1);
        if (!hidden) counts[@(-1)] = @(counts[@(-1)].integerValue + 1);
        if (filter >= 0 ? label != filter : hidden && !everyone) return NO;
        if (!query.length) return YES;
        NSString *hay = HTFold([@[c.name, c.phone, c.address, c.note, c.threadTitle, c.twin.name ?: @"", c.twin.phone ?: @"", c.twin.address ?: @"", c.twin.note ?: @""] componentsJoinedByString:@"\n"]);
        return [hay containsString:query];
    }]];
    // Khách ghim lên đầu, rồi theo đúng ngày hiện ở góc khung, mới nhất trước. Xem lịch hẹn thì xếp theo giờ hẹn.
    _shown = [_shown sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(HTCustomer *a, HTCustomer *b) {
        if (onlyDue) return [HTDueCard(a).dueAt compare:HTDueCard(b).dueAt];
        if (HTPinned(a) != HTPinned(b)) return HTPinned(a) ? NSOrderedAscending : NSOrderedDescending;
        return [[self dateOf:b] compare:[self dateOf:a]];
    }];
    [self rebuildWhen];
    if (!onlyDue) _chips.counts = counts;
    if (_merged && !onlyDue) {
        [_source setTitle:[NSString stringWithFormat:@"Cả hai  %ld", (long)(apps.n[0] + apps.n[1] - apps.both)] forSegmentAtIndex:0];
        [_source setTitle:[NSString stringWithFormat:@"Mess  %ld", (long)apps.n[0]] forSegmentAtIndex:1];
        [_source setTitle:[NSString stringWithFormat:@"Zalo  %ld", (long)apps.n[1]] forSegmentAtIndex:2];
    }
    [self layoutHeader];
    // Lâu chưa sao lưu thì nút ⋯ chuyển màu cam.
    _moreItem.tintColor = [HTStore.shared backupIsDue:_mine] ? UIColor.systemOrangeColor : nil;
    _empty.text = _all.count ? _period != HTPeriodAll ? @"Không có khách nào khớp.\nThử đổi khoảng thời gian về Mọi lúc." : query.length ? @"Không có khách nào khớp" : filter < 0 ? @"Không còn khách nào đang theo.\nBấm các nhãn ở trên để xem khách đã ẩn." : @"Chưa có khách nào ở nhãn này" : @"Chưa có khách nào.\nBấm + để thêm khách đầu tiên.";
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
    HTCustomerCell *cell = [tableView dequeueReusableCellWithIdentifier:_merged ? @"merged" : @"c" forIndexPath:indexPath];
    HTCustomer *c = _shown[indexPath.row];
    __weak typeof(self) weakSelf = self;
    cell.onChat = self.onPick ? nil : ^{ [weakSelf chatFor:c]; };
    cell.onTwin = c.twin && !self.onPick ? ^{ HTShareOpen(c.twin, NO, weakSelf); } : nil;
    cell.onLabel = self.onPick || c.foreignLabel ? nil : ^(int64_t labelID) { [weakSelf move:c to:labelID]; };
    [cell show:c date:[self dateOf:c]];
    return cell;
}

/// Chuyển khách sang nhãn khác ngay trong danh sách.
- (void)move:(HTCustomer *)c to:(int64_t)labelID {
    int64_t old = c.labelID;
    NSDate *edited = c.updatedAt;
    if (labelID == HTNewer(c).labelID) return;
    if (![HTStore.shared setLabel:labelID updated:[NSDate date] for:c]) { HTShowError(self, @"Không đổi được nhãn", nil); return; }
    [self refresh];
    __weak typeof(self) weakSelf = self;
    NSString *text = [NSString stringWithFormat:@"%@ → %@", c.name.length ? c.name : c.phone, [HTStore.shared labelWithID:labelID].name];
    HTNotice(self.navigationController.view, text, ^{
        [HTStore.shared setLabel:old updated:edited for:c];
        [weakSelf reload];
    });
}

#pragma mark - Ghim và nhắc hẹn

- (void)togglePin:(HTCustomer *)c {
    c.pinned = !c.pinned;
    if (![HTStore.shared saveExtras:c]) { c.pinned = !c.pinned; HTShowError(self, @"Không ghim được", nil); return; }
    [[UIImpactFeedbackGenerator new] impactOccurred];
    [self refresh];
}

- (void)remind:(HTCustomer *)c {
    __weak typeof(self) weakSelf = self;
    [HTReminderViewController showFor:c from:self done:^{ [weakSelf refresh]; }];
}

- (void)finishDue:(HTCustomer *)c {
    NSDate *date = c.dueAt;
    NSString *text = c.dueText;
    if (!HTSetDue(c, nil, @"")) { HTShowError(self, @"Không lưu được", nil); return; }
    [self refresh];
    __weak typeof(self) weakSelf = self;
    HTNotice(self.navigationController.view, [@"Đã xong: " stringByAppendingString:c.name.length ? c.name : c.phone], ^{
        HTSetDue(c, date, text);
        [weakSelf reload];
    });
}

/// Vuốt thẻ sang trái: nhắc hẹn, ghim, và Xong nếu đang có hẹn. Khách của app kia thì sửa bên app đó.
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    HTCustomer *c = _shown[indexPath.row];
    if (self.onPick || c.foreignLabel) return nil;
    __weak typeof(self) weakSelf = self;
    UIContextualAction *due = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:c.dueAt ? @"Đổi hẹn" : @"Nhắc hẹn"
        handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) { done(YES); [weakSelf remind:c]; }];
    due.image = [UIImage systemImageNamed:@"bell.fill"];
    due.backgroundColor = HTColor(0x1769D6);
    UIContextualAction *pin = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:c.pinned ? @"Bỏ ghim" : @"Ghim"
        handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) { done(YES); [weakSelf togglePin:c]; }];
    pin.image = [UIImage systemImageNamed:c.pinned ? @"pin.slash.fill" : @"pin.fill"];
    pin.backgroundColor = HTColor(0xB3640A);
    NSMutableArray *actions = [NSMutableArray arrayWithObjects:due, pin, nil];
    if (c.dueAt) {
        UIContextualAction *finish = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Xong"
            handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) { done(YES); [weakSelf finishDue:c]; }];
        finish.image = [UIImage systemImageNamed:@"checkmark"];
        finish.backgroundColor = HTColor(0x23794A);
        [actions insertObject:finish atIndex:0];
    }
    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:actions];
    cfg.performsFirstActionWithFullSwipe = NO;
    return cfg;
}

/// Nhấn giữ thẻ: cùng các việc như khi vuốt.
- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point {
    HTCustomer *c = _shown[indexPath.row];
    if (self.onPick || c.foreignLabel) return nil;
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        NSMutableArray *items = [NSMutableArray array];
        if (c.dueAt) [items addObject:[UIAction actionWithTitle:@"Đã xong lịch hẹn" image:[UIImage systemImageNamed:@"checkmark.circle"] identifier:nil
                                                        handler:^(__kindof UIAction *a) { [weakSelf finishDue:c]; }]];
        [items addObject:[UIAction actionWithTitle:c.dueAt ? @"Đổi lịch hẹn…" : @"Nhắc hẹn…" image:[UIImage systemImageNamed:@"bell"] identifier:nil
                                           handler:^(__kindof UIAction *a) { [weakSelf remind:c]; }]];
        [items addObject:[UIAction actionWithTitle:c.pinned ? @"Bỏ ghim" : @"Ghim lên đầu" image:[UIImage systemImageNamed:c.pinned ? @"pin.slash" : @"pin"] identifier:nil
                                           handler:^(__kindof UIAction *a) { [weakSelf togglePin:c]; }]];
        return [UIMenu menuWithTitle:@"" children:items];
    }];
}

static NSString *HTBrief(HTCustomer *c) {
    NSString *note = [c.note stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    if (note.length > 70) note = [[note substringWithRange:[note rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 70)]] stringByAppendingString:@"…"];
    NSString *name = c.name.length ? c.name : c.phone;
    return note.length ? [NSString stringWithFormat:@"%@: %@", name, note] : name;
}

/// Hỏi từng cặp trùng SĐT. Có thể là hai người khác nhau dùng chung một số, nên không bao giờ tự gộp.
- (void)askNext {
    if (!_asks.count || self.presentedViewController) return;
    HTCustomer *a = _asks[0][0], *b = _asks[0][1];
    HTCustomer *m = HTIsZalo ? b : a, *z = HTIsZalo ? a : b;
    NSString *detail = [NSString stringWithFormat:@"Mess · %@\nZalo · %@\nCùng số %@", HTBrief(m), HTBrief(z), a.phone];
    HTSheet *sheet = [[HTSheet alloc] initWithName:@"Hai thẻ này là một người?" detail:detail];
    NSString *face = a.avatar.length ? a.avatar : b.avatar;
    __weak HTSheet *weakSheet = sheet;
    if (face.length) HTPhotoLoad(face, 260, ^(UIImage *image) { if (image) weakSheet.avatar = image; });
    void (^answer)(BOOL) = ^(BOOL same) {
        if (!HTShareSetSame(a, b, same)) { HTShowError(self, @"Không ghi được vào thư mục chung", nil); return; }
        [self reload];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self askNext]; });
    };
    sheet.primary = @[
        [HTSheetItem title:@"Gộp lại" symbol:@"person.2.fill" rgb:0x1769D6 action:^{ answer(YES); }],
        [HTSheetItem title:@"Khác người" symbol:@"xmark" rgb:0x5F626B action:^{ answer(NO); }],
    ];
    [self presentViewController:sheet animated:YES completion:nil];
}

/// Khách đã gộp: chọn mở thẻ bên nào, hoặc tách ra.
- (void)peekBoth:(HTCustomer *)c {
    HTCustomer *t = c.twin;
    NSMutableArray *lines = [NSMutableArray arrayWithObject:@"Khách ở cả Mess và Zalo"];
    NSString *phone = c.phone.length ? c.phone : t.phone;
    if (phone.length) [lines addObject:phone];
    [lines addObject:[NSString stringWithFormat:@"%@ · %@", HTIsZalo ? @"Zalo" : @"Mess", HTBrief(c)]];
    [lines addObject:[NSString stringWithFormat:@"%@ · %@", HTIsZalo ? @"Mess" : @"Zalo", HTBrief(t)]];
    HTSheet *sheet = [[HTSheet alloc] initWithName:c.name.length ? c.name : c.phone detail:[lines componentsJoinedByString:@"\n"]];
    NSString *face = c.avatar.length ? c.avatar : t.avatar;
    __weak HTSheet *weakSheet = sheet;
    if (face.length) HTPhotoLoad(face, 260, ^(UIImage *image) { if (image) weakSheet.avatar = image; });
    sheet.primary = @[
        [HTSheetItem title:HTIsZalo ? @"Thẻ Zalo" : @"Thẻ Mess" symbol:@"person.text.rectangle" rgb:HTIsZalo ? 0x0B63E5 : 0x7A35E0 action:^{
            [self.navigationController pushViewController:[[HTEditViewController alloc] initWithCustomer:c] animated:YES];
        }],
        [HTSheetItem title:HTIsZalo ? @"Thẻ Mess" : @"Thẻ Zalo" symbol:@"person.text.rectangle" rgb:HTIsZalo ? 0x7A35E0 : 0x0B63E5 action:^{ HTShareOpen(t, YES, self); }],
    ];
    NSMutableArray *small = [NSMutableArray array];
    if (phone.length) [small addObject:[HTSheetItem title:@"Gọi" symbol:@"phone.fill" rgb:0x23794A action:^{ HTCall(phone); }]];
    [small addObject:[HTSheetItem title:@"Tách hai thẻ" symbol:@"arrow.triangle.branch" rgb:0x6B6775 action:^{
        if (!HTShareSetSame(c, t, NO)) { HTShowError(self, @"Không ghi được vào thư mục chung", nil); return; }
        [self reload];
        HTNotice(self.navigationController.view, @"Đã tách thành hai thẻ", ^{ HTShareSetSame(c, t, YES); [self reload]; });
    }]];
    sheet.small = small;
    [self presentViewController:sheet animated:YES completion:nil];
}

/// Khách của app kia: xem nhanh; sửa thì chuyển sang app đó.
- (void)peek:(HTCustomer *)c {
    NSMutableArray *lines = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"Khách bên %@ · %@", HTOtherApp, c.foreignLabel.name]];
    if (c.dueAt) [lines addObject:[NSString stringWithFormat:@"Hẹn: %@ %@", HTDueWhen(c.dueAt), c.dueText]];
    for (NSString *s in @[c.phone, c.address, c.note]) if (s.length) [lines addObject:s];
    HTSheet *sheet = [[HTSheet alloc] initWithName:c.name.length ? c.name : c.phone detail:[lines componentsJoinedByString:@"\n"]];
    NSMutableArray *primary = [NSMutableArray array], *small = [NSMutableArray array];
    if (c.threadTitle.length) [primary addObject:[HTSheetItem title:@"Mở chat" symbol:@"message.fill" rgb:HTIsZalo ? 0x7A35E0 : 0x0B63E5 action:^{ HTShareOpen(c, NO, self); }]];
    if (c.phone.length) {
        [primary addObject:[HTSheetItem title:@"Gọi" symbol:@"phone.fill" rgb:0x23794A action:^{ HTCall(c.phone); }]];
        [small addObject:[HTSheetItem title:@"Copy SĐT" symbol:@"doc.on.doc" rgb:0x6B6775 action:^{ UIPasteboard.generalPasteboard.string = c.phone; }]];
    }
    [small addObject:[HTSheetItem title:[@"Sửa bên " stringByAppendingString:HTIsZalo ? @"Mess" : @"Zalo"] symbol:@"pencil" rgb:0xB3640A action:^{ HTShareOpen(c, YES, self); }]];
    sheet.primary = primary;
    sheet.small = small;
    __weak HTSheet *weakSheet = sheet;
    if (c.avatar.length) HTPhotoLoad(c.avatar, 260, ^(UIImage *image) { if (image) weakSheet.avatar = image; });
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)chatFor:(HTCustomer *)c {
    if (c.foreignLabel) { HTShareOpen(c, NO, self); return; }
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
    if (c.foreignLabel) { [self peek:c]; return; }
    if (c.twin) { [self peekBoth:c]; return; }
    [self.navigationController pushViewController:[[HTEditViewController alloc] initWithCustomer:c] animated:YES];
}

@end
