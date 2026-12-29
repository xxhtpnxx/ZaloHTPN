#import "HTIsland.h"
#import "HTUI.h"

static NSString *const kOffKey = @"ZaloHTPN.islandOff";
static const CGFloat kIslandWidth = 126, kIslandHeight = 37, kGap = 4, kBadge = 22;

BOOL HTIslandEnabled(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:kOffKey]; }
void HTSetIslandEnabled(BOOL enabled) { [NSUserDefaults.standardUserDefaults setBool:!enabled forKey:kOffKey]; }

// Máy có đảo thì vùng an toàn phía trên từ 59 điểm; máy tai thỏ nhiều nhất là 50.
BOOL HTHasIsland(UIWindow *window) {
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone && window.safeAreaInsets.top >= 55 &&
           window.bounds.size.height > window.bounds.size.width;
}

@implementation HTIsland {
    CAShapeLayer *_ring;
    UIImageView *_badge;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _ring = [CAShapeLayer layer];
        _ring.fillColor = UIColor.clearColor.CGColor;
        _ring.lineWidth = 2.5;
        [self.layer addSublayer:_ring];
        _badge = [UIImageView new];
        _badge.contentMode = UIViewContentModeCenter;
        _badge.tintColor = UIColor.whiteColor;
        _badge.layer.cornerRadius = kBadge / 2;
        [self addSubview:_badge];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}

- (void)placeInWidth:(CGFloat)width safeTop:(CGFloat)top {
    CGFloat w = kIslandWidth + 2 * kGap, h = kIslandHeight + 2 * kGap;
    CGFloat y = top > 60 ? 14 : 11.3; // dòng 16 Pro trở đi đảo nằm thấp hơn một chút
    self.frame = CGRectMake((width - w) / 2, y - kGap, w, h + kBadge / 2 + 2);
    CGRect ring = CGRectInset(CGRectMake(0, 0, w, h), 1.25, 1.25);
    _ring.path = [UIBezierPath bezierPathWithRoundedRect:ring cornerRadius:ring.size.height / 2].CGPath;
    // Tâm biểu tượng thấp hơn mép viền một chút để không bị đảo che.
    _badge.frame = CGRectMake((w - kBadge) / 2, h - kBadge / 2 + 3, kBadge, kBadge);
}

- (void)showImage:(UIImage *)image color:(UIColor *)color {
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightBold];
    _badge.image = [image imageByApplyingSymbolConfiguration:size];
    _badge.backgroundColor = color;
    _ring.strokeColor = [color resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}

// Cả đảo chạm được. Phần dưới viền chỉ nhận chạm quanh biểu tượng, để không chặn thanh tiêu đề.
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event {
    CGFloat h = kIslandHeight + 2 * kGap;
    if (CGRectContainsPoint(CGRectMake(0, -8, self.bounds.size.width, h + 8), p)) return YES;
    return CGRectContainsPoint(CGRectInset(_badge.frame, -11, -5), p);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.5 : 1;
}

@end
