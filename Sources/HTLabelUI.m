#import "HTUI.h"

UIColor *HTColor(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

UIImage *HTDot(uint32_t rgb) {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:11];
    return [[UIImage systemImageNamed:@"circle.fill" withConfiguration:cfg] imageWithTintColor:HTColor(rgb)
                                                                                 renderingMode:UIImageRenderingModeAlwaysOriginal];
}

#pragma mark - Hàng nhãn

static const CGFloat kChipHeight = 34, kChipGap = 8;
const CGFloat HTChipBarHeight = 2 * 34 + 8 + 2 * 10;

@implementation HTChipBar {
    UIScrollView *_scroll;
    NSMutableArray<UIButton *> *_chips;
    NSMutableArray<NSNumber *> *_widths;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _selectedID = HTDefaultLabelID;
        _chips = [NSMutableArray array];
        _widths = [NSMutableArray array];
        _scroll = [[UIScrollView alloc] initWithFrame:self.bounds];
        _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _scroll.showsHorizontalScrollIndicator = NO;
        _scroll.contentInset = UIEdgeInsetsMake(0, 16, 0, 16);
        [self addSubview:_scroll];
    }
    return self;
}

- (CGFloat)widthFrom:(NSUInteger)from to:(NSUInteger)to {
    CGFloat w = 0;
    for (NSUInteger i = from; i < to; i++) w += _widths[i].doubleValue + (i > from ? kChipGap : 0);
    return w;
}

/// Chia nhãn thành 2 dòng dài gần bằng nhau, giữ thứ tự. Nhiều quá thì cả hai dòng cùng vuốt ngang.
- (void)layoutChips {
    NSUInteger n = _chips.count, split = n;
    CGFloat best = CGFLOAT_MAX;
    for (NSUInteger i = 1; i <= n; i++) {
        CGFloat w = MAX([self widthFrom:0 to:i], [self widthFrom:i to:n]);
        if (w < best) { best = w; split = i; }
    }
    CGFloat x = 0, y = 10;
    for (NSUInteger i = 0; i < n; i++) {
        if (i == split) { x = 0; y += kChipHeight + kChipGap; }
        _chips[i].frame = CGRectMake(x, y, _widths[i].doubleValue, kChipHeight);
        x += _widths[i].doubleValue + kChipGap;
    }
    _scroll.contentSize = CGSizeMake(n ? best : 0, HTChipBarHeight);
}

- (void)add:(UIButton *)chip title:(NSString *)title image:(BOOL)image {
    CGFloat text = [title sizeWithAttributes:@{NSFontAttributeName: [self chipFont]}].width;
    [_widths addObject:@(ceil(text) + 24 + (image ? 21 : 0))];
    [_chips addObject:chip];
    [_scroll addSubview:chip];
}

- (UIFont *)chipFont { return [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]; }

- (void)setSelectedID:(int64_t)selectedID {
    _selectedID = selectedID;
    [self reload];
}

- (UIButton *)chip:(NSString *)title image:(UIImage *)image selected:(BOOL)selected color:(UIColor *)color action:(void (^)(void))action {
    UIButtonConfiguration *cfg = UIButtonConfiguration.grayButtonConfiguration;
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: [self chipFont]}];
    cfg.titleLineBreakMode = NSLineBreakByTruncatingTail;
    cfg.image = image;
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:11];
    cfg.imagePadding = 6;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(6, 10, 6, 10);
    cfg.baseForegroundColor = UIColor.labelColor;
    if (selected) {
        cfg.background.backgroundColor = [color colorWithAlphaComponent:0.22];
        cfg.background.strokeColor = color;
        cfg.background.strokeWidth = 1.5;
        if (!image) { // "Tất cả"
            cfg.background.backgroundColor = cfg.background.strokeColor = HTColor(0x1769D6);
            cfg.baseForegroundColor = UIColor.whiteColor;
        }
    }
    UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:[UIAction actionWithHandler:^(__kindof UIAction *a) { action(); }]];
    if (selected) b.accessibilityTraits |= UIAccessibilityTraitSelected;
    return b;
}

- (void)reload {
    for (UIView *v in _chips) [v removeFromSuperview];
    [_chips removeAllObjects];
    [_widths removeAllObjects];
    __weak typeof(self) weakSelf = self;
    if (_showsAll)
        [self add:[self chip:@"Tất cả" image:nil selected:_selectedID == -1 color:UIColor.systemBlueColor
                      action:^{ [weakSelf pick:-1]; }] title:@"Tất cả" image:NO];
    for (HTLabel *l in HTStore.shared.labels) {
        int64_t rowID = l.rowID;
        UIButton *b = [self chip:l.name image:HTDot(l.rgb) selected:_selectedID == rowID color:HTColor(l.rgb)
                          action:^{ [weakSelf pick:rowID]; }];
        NSMutableArray *menu = [NSMutableArray arrayWithObject:
            [UIAction actionWithTitle:@"Sửa nhãn" image:[UIImage systemImageNamed:@"pencil"] identifier:nil
                              handler:^(__kindof UIAction *a) { [weakSelf edit:l]; }]];
        if (rowID != HTDefaultLabelID) {
            UIAction *del = [UIAction actionWithTitle:@"Xóa nhãn" image:[UIImage systemImageNamed:@"trash"] identifier:nil
                                              handler:^(__kindof UIAction *a) { [weakSelf confirmRemove:l]; }];
            del.attributes = UIMenuElementAttributesDestructive;
            [menu addObject:del];
        }
        b.menu = [UIMenu menuWithTitle:l.name children:menu]; // hiện khi nhấn giữ
        [self add:b title:l.name image:YES];
    }
    [self add:[self chip:@"Thêm nhãn" image:[UIImage systemImageNamed:@"plus"] selected:NO color:UIColor.systemBlueColor
                  action:^{ [weakSelf edit:nil]; }] title:@"Thêm nhãn" image:YES];
    [self layoutChips];
}

- (void)pick:(int64_t)labelID {
    self.selectedID = labelID;
    if (self.onPick) self.onPick(labelID);
}

- (void)edit:(HTLabel *)label {
    __weak typeof(self) weakSelf = self;
    HTLabelEditViewController *vc = [[HTLabelEditViewController alloc] initWithLabel:label done:^(HTLabel *saved) {
        // Trong thẻ khách, nhãn vừa tạo được chọn luôn.
        if (!label && !weakSelf.showsAll) [weakSelf pick:saved.rowID];
        else [weakSelf reload];
        if (weakSelf.onChange) weakSelf.onChange();
    }];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    [self.host presentViewController:nav animated:YES completion:nil];
}

- (void)confirmRemove:(HTLabel *)label {
    NSString *title = [NSString stringWithFormat:@"Xóa nhãn \"%@\"?", label.name];
    NSString *msg = [NSString stringWithFormat:@"Khách đang có nhãn này sẽ chuyển về \"%@\".", [HTStore.shared labelWithID:HTDefaultLabelID].name];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Giữ lại" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xóa" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        NSError *error;
        if (![HTStore.shared removeLabel:label error:&error]) { HTShowError(self.host, @"Không xóa được nhãn", error); return; }
        if (self.selectedID == label.rowID) [self pick:self.showsAll ? -1 : HTDefaultLabelID];
        else [self reload];
        if (self.onChange) self.onChange();
    }]];
    [self.host presentViewController:a animated:YES completion:nil];
}

@end

#pragma mark - Thêm, sửa nhãn

static const uint32_t kPalette[] = {0x0A7AFF, 0x12A5B8, 0x2FA84F, 0x8DB600, 0xF2B705, 0xF08C00, 0xE03B3B, 0xE5528D, 0x8E5BD9, 0x7A7F87};
static const NSInteger kPaletteCount = sizeof kPalette / sizeof *kPalette;

@implementation HTLabelEditViewController {
    HTLabel *_label;
    uint32_t _rgb;
    UITextField *_field;
    NSMutableArray<UIButton *> *_swatches;
    void (^_done)(HTLabel *);
}

- (instancetype)initWithLabel:(HTLabel *)label done:(void (^)(HTLabel *))done {
    if ((self = [super init])) {
        _label = label;
        _rgb = label ? label.rgb : kPalette[HTStore.shared.labels.count % kPaletteCount];
        _done = [done copy];
        self.title = label ? @"Sửa nhãn" : @"Nhãn mới";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = HTBackground(NO);
    HTApplyLook(self.navigationController);
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Hủy" style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Lưu" style:UIBarButtonItemStyleDone target:self action:@selector(save)];

    _field = [UITextField new];
    _field.placeholder = @"Tên nhãn, ví dụ: Khách sỉ";
    _field.text = _label.name;
    _field.borderStyle = UITextBorderStyleRoundedRect;
    _field.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _field.returnKeyType = UIReturnKeyDone;
    [_field addTarget:self action:@selector(save) forControlEvents:UIControlEventEditingDidEndOnExit];
    [_field.heightAnchor constraintEqualToConstant:44].active = YES;

    UIStackView *column = [[UIStackView alloc] initWithArrangedSubviews:@[_field]];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 16;
    _swatches = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (NSInteger row = 0; row < 2; row++) {
        UIStackView *line = [UIStackView new];
        line.distribution = UIStackViewDistributionEqualCentering;
        for (NSInteger i = row * 5; i < row * 5 + 5; i++) {
            uint32_t rgb = kPalette[i];
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.backgroundColor = HTColor(rgb);
            b.tintColor = UIColor.whiteColor;
            b.layer.cornerRadius = 22;
            b.tag = rgb;
            b.accessibilityLabel = [NSString stringWithFormat:@"Màu %ld", (long)i + 1];
            [b addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) { [weakSelf choose:rgb]; }] forControlEvents:UIControlEventTouchUpInside];
            [NSLayoutConstraint activateConstraints:@[[b.widthAnchor constraintEqualToConstant:44], [b.heightAnchor constraintEqualToConstant:44]]];
            [line addArrangedSubview:b];
            [_swatches addObject:b];
        }
        [column addArrangedSubview:line];
    }
    column.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:column];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [column.topAnchor constraintEqualToAnchor:g.topAnchor constant:20],
        [column.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],
        [column.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-20],
    ]];
    [self choose:_rgb];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_label) [_field becomeFirstResponder];
}

- (void)choose:(uint32_t)rgb {
    _rgb = rgb;
    for (UIButton *b in _swatches) {
        BOOL on = (uint32_t)b.tag == rgb;
        [b setImage:on ? [UIImage systemImageNamed:@"checkmark"] : nil forState:UIControlStateNormal];
        b.accessibilityTraits = on ? UIAccessibilityTraitButton | UIAccessibilityTraitSelected : UIAccessibilityTraitButton;
    }
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)save {
    NSString *name = [_field.text ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length) { HTShowError(self, @"Nhập tên nhãn", nil); return; }
    for (HTLabel *l in HTStore.shared.labels)
        if (l.rowID != (_label ? _label.rowID : -1) && [l.name caseInsensitiveCompare:name] == NSOrderedSame) {
            HTShowError(self, @"Đã có nhãn tên này", nil);
            return;
        }
    HTLabel *l = [HTLabel new];
    l.rowID = _label ? _label.rowID : -1;
    l.name = name;
    l.rgb = _rgb;
    NSError *error;
    if (![HTStore.shared saveLabel:l error:&error]) { HTShowError(self, @"Không lưu được nhãn", error); return; }
    void (^done)(HTLabel *) = _done;
    [self dismissViewControllerAnimated:YES completion:^{ done(l); }];
}

@end
