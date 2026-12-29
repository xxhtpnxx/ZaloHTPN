#import "HTUI.h"

@implementation HTSheetItem {
    @public
    NSString *_title, *_symbol;
    uint32_t _rgb;
    void (^_action)(void);
}
+ (instancetype)title:(NSString *)title symbol:(NSString *)symbol rgb:(uint32_t)rgb action:(void (^)(void))action {
    HTSheetItem *i = [self new];
    i->_title = title;
    i->_symbol = symbol;
    i->_rgb = rgb;
    i->_action = [action copy];
    return i;
}
@end

/// Nút nền bo góc, mờ đi khi chạm. Tự vẽ để nội dung bên trong luôn nằm trên nền.
@interface HTBox : UIButton
@end
@implementation HTBox
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.55 : 1;
}
@end

@interface HTNoticeView : UIView
@property (nonatomic, copy) void (^undo)(void);
@end
@implementation HTNoticeView
- (void)close {
    [UIView animateWithDuration:0.2 animations:^{ self.alpha = 0; } completion:^(BOOL ok) { [self removeFromSuperview]; }];
}
- (void)tap {
    void (^undo)(void) = self.undo;
    self.undo = nil;
    [self close];
    if (undo) undo();
}
@end

void HTNotice(UIView *host, NSString *text, void (^undo)(void)) {
    for (UIView *v in [host.subviews copy]) if ([v isKindOfClass:HTNoticeView.class]) [v removeFromSuperview];
    HTNoticeView *box = [HTNoticeView new];
    box.undo = undo;
    box.backgroundColor = HTColor(0x3A3A3D);
    box.layer.cornerRadius = 10;
    box.layer.shadowOpacity = 0.3;
    box.layer.shadowRadius = 8;
    box.layer.shadowOffset = CGSizeMake(0, 3);
    UILabel *label = [UILabel new];
    label.text = text;
    label.textColor = UIColor.whiteColor;
    label.numberOfLines = 2;
    label.font = [UIFont systemFontOfSize:15];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:@"Hoàn tác" forState:UIControlStateNormal];
    button.tintColor = HTColor(0x6DB3FF);
    button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [button addTarget:box action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
    [button setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [button setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, button]];
    row.spacing = 12;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = box.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:row];
    [host addSubview:box];
    [NSLayoutConstraint activateConstraints:@[
        [box.leadingAnchor constraintEqualToAnchor:host.leadingAnchor constant:10],
        [box.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:-10],
        [box.bottomAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.bottomAnchor constant:-8],
        [row.topAnchor constraintEqualToAnchor:box.topAnchor constant:3],
        [row.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-3],
        [row.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14],
        [row.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-12],
        [button.heightAnchor constraintEqualToConstant:44],
    ]];
    __weak HTNoticeView *weakBox = box;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weakBox close]; });
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
}

static UIColor *HTPair(uint32_t light, uint32_t dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return HTColor(t.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light);
    }];
}

@implementation HTSheet {
    NSString *_name, *_detail;
    UIView *_dim;
    UIStackView *_panel;
    UIImageView *_face;
    UILabel *_letter;
}

- (instancetype)initWithName:(NSString *)name detail:(NSString *)detail {
    if ((self = [super init])) {
        _name = name;
        _detail = detail;
        _primary = _rows = _small = @[];
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

- (void)setAvatar:(UIImage *)avatar {
    _avatar = avatar;
    _face.image = avatar;
    _letter.hidden = avatar != nil;
}

static UIStackView *HTStack(NSArray<UIView *> *views, UILayoutConstraintAxis axis, CGFloat spacing) {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.axis = axis;
    s.spacing = spacing;
    return s;
}

- (UIView *)head {
    _face = [UIImageView new];
    _face.contentMode = UIViewContentModeScaleAspectFill;
    _face.clipsToBounds = YES;
    _face.layer.cornerRadius = 17;
    _face.backgroundColor = HTColor(0x4F7299);
    _letter = [UILabel new];
    NSString *last = [_name componentsSeparatedByString:@" "].lastObject;
    _letter.text = last.length ? [last substringWithRange:[last rangeOfComposedCharacterSequenceAtIndex:0]].uppercaseString : @"";
    _letter.textColor = UIColor.whiteColor;
    _letter.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    _letter.translatesAutoresizingMaskIntoConstraints = NO;
    [_face addSubview:_letter];
    [NSLayoutConstraint activateConstraints:@[
        [_face.widthAnchor constraintEqualToConstant:34], [_face.heightAnchor constraintEqualToConstant:34],
        [_letter.centerXAnchor constraintEqualToAnchor:_face.centerXAnchor], [_letter.centerYAnchor constraintEqualToAnchor:_face.centerYAnchor],
    ]];
    UILabel *name = [UILabel new], *detail = [UILabel new];
    name.text = _name;
    name.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    detail.text = _detail;
    detail.font = [UIFont systemFontOfSize:13];
    detail.numberOfLines = 6;
    detail.textColor = HTPair(0x5F636B, 0xB4B4BD);
    UIStackView *row = HTStack(@[_face, HTStack(@[name, detail], UILayoutConstraintAxisVertical, 1)], UILayoutConstraintAxisHorizontal, 10);
    row.alignment = UIStackViewAlignmentCenter;
    self.avatar = _avatar;
    return row;
}

- (UIButton *)box:(HTSheetItem *)item color:(UIColor *)color height:(CGFloat)height {
    UIButton *b = [HTBox buttonWithType:UIButtonTypeCustom];
    b.backgroundColor = color;
    b.layer.cornerRadius = 11;
    b.accessibilityLabel = item->_title;
    [b.heightAnchor constraintEqualToConstant:height].active = YES;
    __weak typeof(self) weakSelf = self;
    [b addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) { [weakSelf finish:item->_action]; }] forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)put:(UIView *)content into:(UIButton *)b centered:(BOOL)centered {
    content.userInteractionEnabled = NO;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [b addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.centerYAnchor constraintEqualToAnchor:b.centerYAnchor],
        [content.leadingAnchor constraintGreaterThanOrEqualToAnchor:b.leadingAnchor constant:centered ? 5 : 12],
        [content.trailingAnchor constraintLessThanOrEqualToAnchor:b.trailingAnchor constant:centered ? -5 : -12],
        centered ? [content.centerXAnchor constraintEqualToAnchor:b.centerXAnchor] : [content.leadingAnchor constraintEqualToAnchor:b.leadingAnchor constant:12],
    ]];
}

- (UILabel *)label:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = [UIFont systemFontOfSize:size weight:weight];
    l.textColor = color;
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.75;
    return l;
}

- (UIImageView *)icon:(NSString *)symbol size:(CGFloat)size {
    UIImageView *i = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]]];
    i.tintColor = UIColor.whiteColor;
    i.contentMode = UIViewContentModeCenter;
    [i setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [i setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return i;
}

- (UIView *)tile:(HTSheetItem *)item {
    UIImageView *i = [self icon:item->_symbol size:13];
    i.backgroundColor = HTColor(item->_rgb);
    i.clipsToBounds = YES;
    i.layer.cornerRadius = 8;
    [NSLayoutConstraint activateConstraints:@[[i.widthAnchor constraintEqualToConstant:28], [i.heightAnchor constraintEqualToConstant:28]]];
    return i;
}

- (void)loadView {
    UIView *root = [UIView new];
    self.view = root;
    _dim = [UIView new];
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    _dim.frame = root.bounds;
    _dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_dim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(cancel)]];
    [root addSubview:_dim];

    UIColor *panel = HTPair(0xF2F3F6, 0x26262B), *cell = HTPair(0xFFFFFF, 0x36363E);
    NSMutableArray *lines = [NSMutableArray arrayWithObject:[self head]];
    if (_primary.count) {
        NSMutableArray *views = [NSMutableArray array];
        for (HTSheetItem *item in _primary) {
            UIButton *b = [self box:item color:HTColor(item->_rgb) height:44];
            UIStackView *in = HTStack(@[[self icon:item->_symbol size:14], [self label:item->_title size:15 weight:UIFontWeightSemibold color:UIColor.whiteColor]],
                                      UILayoutConstraintAxisHorizontal, 7);
            [self put:in into:b centered:YES];
            [views addObject:b];
        }
        UIStackView *row = HTStack(views, UILayoutConstraintAxisHorizontal, 8);
        row.distribution = UIStackViewDistributionFillEqually;
        [lines addObject:row];
    }
    for (HTSheetItem *item in _rows) {
        UIButton *b = [self box:item color:cell height:44];
        UIStackView *in = HTStack(@[[self tile:item], [self label:item->_title size:15 weight:UIFontWeightRegular color:UIColor.labelColor]], UILayoutConstraintAxisHorizontal, 10);
        in.alignment = UIStackViewAlignmentCenter;
        [self put:in into:b centered:NO];
        [lines addObject:b];
    }
    if (_small.count) {
        NSMutableArray *views = [NSMutableArray array];
        for (HTSheetItem *item in _small) {
            UIButton *b = [self box:item color:cell height:70];
            UIStackView *in = HTStack(@[[self tile:item], [self label:item->_title size:13 weight:UIFontWeightRegular color:UIColor.labelColor]], UILayoutConstraintAxisVertical, 6);
            in.alignment = UIStackViewAlignmentCenter;
            [self put:in into:b centered:YES];
            [views addObject:b];
        }
        UIStackView *row = HTStack(views, UILayoutConstraintAxisHorizontal, 8);
        row.distribution = UIStackViewDistributionFillEqually;
        [lines addObject:row];
    }
    UIStackView *box = HTStack(lines, UILayoutConstraintAxisVertical, 8);
    [box setCustomSpacing:11 afterView:lines[0]];
    box.layoutMarginsRelativeArrangement = YES;
    box.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 12, 12, 12);
    box.backgroundColor = panel;
    box.layer.cornerRadius = 18;

    HTSheetItem *no = [HTSheetItem title:@"Hủy" symbol:@"" rgb:0 action:^{}];
    UIButton *cancel = [self box:no color:panel height:46];
    [self put:[self label:@"Hủy" size:16 weight:UIFontWeightSemibold color:UIColor.labelColor] into:cancel centered:YES];

    _panel = HTStack(@[box, cancel], UILayoutConstraintAxisVertical, 8);
    _panel.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:_panel];
    NSLayoutConstraint *left = [_panel.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:8];
    left.priority = 999; // máy tính bảng: không rộng quá 480
    [NSLayoutConstraint activateConstraints:@[
        left,
        [_panel.centerXAnchor constraintEqualToAnchor:root.centerXAnchor],
        [_panel.widthAnchor constraintLessThanOrEqualToConstant:480],
        [_panel.bottomAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.bottomAnchor constant:-4],
    ]];
    root.accessibilityViewIsModal = YES;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!animated) return;
    _panel.transform = CGAffineTransformMakeTranslation(0, 220);
    [UIView animateWithDuration:0.32 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{ self->_panel.transform = CGAffineTransformIdentity; } completion:nil];
}

- (void)cancel { [self finish:nil]; }

- (BOOL)accessibilityPerformEscape {
    [self cancel];
    return YES;
}

- (void)finish:(void (^)(void))then {
    if (self.beingDismissed) return; // chạm hai lần liền
    [self dismissViewControllerAnimated:YES completion:then];
}

@end
