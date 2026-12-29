#import "HTIsland.h"

static NSString *const kPlaceKey = @"ZaloHTPN.buttonPlace";
static NSString *const kEdgeKey = @"ZaloHTPN.edgeY"; // tỉ lệ 0…1 theo chiều dọc
static const CGFloat kIslandWidth = 126, kIslandHeight = 37;
static const CGFloat kCircle = 20; // nhỏ hơn bên Messenger vì tên khách trong chat Zalo nằm sát ngay dưới
static const BOOL kLightCircle = YES; // thanh tiêu đề Zalo màu xanh: nền trắng, hình màu
static const CGFloat kTabWidth = 14, kTabHeight = 52;

void HTSetPlace(HTButtonPlace place) { [NSUserDefaults.standardUserDefaults setInteger:place forKey:kPlaceKey]; }

HTButtonPlace HTPlace(UIWindow *window) {
    NSInteger p = [NSUserDefaults.standardUserDefaults integerForKey:kPlaceKey];
    if (p < HTButtonUnderIsland || p > HTButtonFloating) p = HTButtonUnderIsland;
    return p == HTButtonUnderIsland && !HTHasIsland(window) ? HTButtonFloating : p;
}

// Máy có đảo thì vùng an toàn phía trên từ 59 điểm; máy tai thỏ nhiều nhất là 50.
BOOL HTHasIsland(UIWindow *window) {
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone && window.safeAreaInsets.top >= 55 &&
           window.bounds.size.height > window.bounds.size.width;
}

@implementation HTFixedButton {
    UIView *_shape;
    UIImageView *_icon;
    UIImage *_image;
    UIColor *_color;
    HTButtonPlace _place;
    UIEdgeInsets _insets;
    BOOL _dragging;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _shape = [UIView new];
        _shape.userInteractionEnabled = NO;
        [self addSubview:_shape];
        _icon = [UIImageView new];
        _icon.contentMode = UIViewContentModeCenter;
        [_shape addSubview:_icon];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
        [self addGestureRecognizer:pan];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}

- (void)place:(HTButtonPlace)place in:(UIView *)root insets:(UIEdgeInsets)insets {
    _insets = insets;
    if (_dragging) return;
    BOOL changed = place != _place;
    _place = place;
    CGSize size = root.bounds.size;
    if (place == HTButtonEdge) {
        CGFloat low = insets.top + 48, high = size.height - insets.bottom - 60 - kTabHeight;
        NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:kEdgeKey];
        CGFloat ratio = [saved isKindOfClass:NSNumber.class] ? MIN(MAX(saved.doubleValue, 0), 1) : 0;
        self.frame = CGRectMake(size.width - kTabWidth, low + ratio * MAX(high - low, 0), kTabWidth, kTabHeight);
        _shape.frame = self.bounds;
        _shape.layer.cornerRadius = kTabWidth / 2;
        _shape.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner; // chỉ bo phía trong màn hình
    } else {
        // Vùng chạm gồm cả đảo; hình tròn nằm trọn bên dưới nên không bị đảo che.
        CGFloat top = insets.top > 60 ? 14 : 11.3; // dòng 16 Pro trở đi đảo nằm thấp hơn một chút
        self.frame = CGRectMake((size.width - kIslandWidth) / 2, top, kIslandWidth, kIslandHeight + 1.5 + kCircle);
        _shape.frame = CGRectMake((kIslandWidth - kCircle) / 2, kIslandHeight + 1.5, kCircle, kCircle);
        _shape.layer.cornerRadius = kCircle / 2;
        _shape.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner;
    }
    _icon.frame = _shape.bounds;
    if (changed) [self draw];
}

- (void)showImage:(UIImage *)image color:(UIColor *)color {
    _image = image;
    _color = color;
    [self draw];
}

- (void)draw {
    BOOL edge = _place == HTButtonEdge, light = kLightCircle && !edge;
    _icon.image = [_image imageByApplyingSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:edge ? 7.5 : kCircle * 0.48
                                                                                                            weight:UIImageSymbolWeightBold]];
    _shape.backgroundColor = light ? UIColor.whiteColor : _color;
    _icon.tintColor = light ? _color : UIColor.whiteColor;
}

- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event {
    if (_place == HTButtonEdge) return CGRectContainsPoint(CGRectMake(-14, -6, kTabWidth + 14, kTabHeight + 12), p);
    if (CGRectContainsPoint(CGRectMake(0, -8, kIslandWidth, kIslandHeight + 8), p)) return YES;
    return CGRectContainsPoint(CGRectInset(_shape.frame, -10, -3), p); // không lấn xuống thanh tiêu đề
}

/// Thanh ở mép kéo lên xuống được, để tránh chỗ đang che.
- (void)drag:(UIPanGestureRecognizer *)pan {
    if (_place != HTButtonEdge) return;
    UIView *root = self.superview;
    CGFloat low = _insets.top + 48, high = root.bounds.size.height - _insets.bottom - 60 - kTabHeight;
    if (high <= low) return;
    _dragging = pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged;
    CGRect f = self.frame;
    f.origin.y = MIN(MAX(f.origin.y + [pan translationInView:root].y, low), high);
    self.frame = f;
    [pan setTranslation:CGPointZero inView:root];
    if (!_dragging) [NSUserDefaults.standardUserDefaults setDouble:(f.origin.y - low) / (high - low) forKey:kEdgeKey];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted == _dimmed ? 1 : 0.5; // nút mờ thì sáng lên khi chạm
}

- (void)setDimmed:(BOOL)dimmed {
    _dimmed = dimmed;
    self.alpha = dimmed ? 0.5 : 1;
}

@end
