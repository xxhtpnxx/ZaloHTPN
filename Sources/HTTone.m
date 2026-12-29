#import "HTUI.h"

static NSString *const kToneKey = @"ZaloHTPN.tone2"; // đổi khóa ở bản có danh sách khung trắng để mọi máy nhận màu mặc định mới
static NSString *const kCustomKey = @"ZaloHTPN.customColor";
const NSInteger HTCustomTone = -1;

// Mỗi tông có hai cặp nền/khối: cho chế độ sáng và chế độ tối. Tông 0 dùng màu gốc của iOS.
static const struct { __unsafe_unretained NSString *name; uint32_t light, lightCard, dark, darkCard; } kTones[] = {
    {@"Gốc (trắng, đen)", 0xFFFFFF, 0xFFFFFF, 0x000000, 0x1C1C1E},
    {@"Đen dịu, xám trắng", 0xF0F2F5, 0xFFFFFF, 0x17181B, 0x26272B},
    {@"Xám nhạt", 0xF1F1F4, 0xFFFFFF, 0x2B2B2F, 0x39393E},
    {@"Xám sáng", 0xE6E6EB, 0xF7F7FA, 0x3A3A40, 0x48484F},
    {@"Xanh dương", 0xE8F1FB, 0xFFFFFF, 0x1E2D40, 0x2A3B51},
    {@"Xanh lá", 0xEAF5ED, 0xFFFFFF, 0x20322A, 0x2C4137},
    {@"Kem ấm", 0xFAF3E6, 0xFFFDF8, 0x352D25, 0x443A30},
    {@"Tím nhạt", 0xF3EEFA, 0xFFFFFF, 0x2F2839, 0x3D354A},
};
const NSInteger HTToneCount = sizeof kTones / sizeof *kTones;

NSString *HTToneName(NSInteger tone) { return kTones[tone].name; }

NSInteger HTTone(void) {
    NSNumber *n = [NSUserDefaults.standardUserDefaults objectForKey:kToneKey];
    NSInteger t = [n isKindOfClass:NSNumber.class] ? n.integerValue : 1;
    return t >= HTCustomTone && t < HTToneCount ? t : 1;
}

void HTSetTone(NSInteger tone) { [NSUserDefaults.standardUserDefaults setInteger:tone forKey:kToneKey]; }

#pragma mark - Màu tự chọn

static uint32_t HTMix(uint32_t a, uint32_t b, double k) { // k = phần của b
    uint32_t out = 0;
    for (int i = 0; i < 24; i += 8) out |= (uint32_t)lround(((a >> i) & 255) * (1 - k) + ((b >> i) & 255) * k) << i;
    return out;
}

/// Độ sáng tương đối theo WCAG.
static double HTLuminance(uint32_t rgb) {
    double v[3];
    for (int i = 0; i < 3; i++) {
        double c = ((rgb >> (16 - 8 * i)) & 255) / 255.0;
        v[i] = c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
    }
    return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
}

static double HTContrast(uint32_t a, uint32_t b) {
    double x = HTLuminance(a), y = HTLuminance(b);
    return (MAX(x, y) + 0.05) / (MIN(x, y) + 0.05);
}

static BOOL HTDarkRGB(uint32_t rgb) { return HTContrast(rgb, 0xFFFFFF) >= HTContrast(rgb, 0x000000); }

static uint32_t HTRGB(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [color getRed:&r green:&g blue:&b alpha:&a]; // bảng màu có thể trả về màu dải rộng, ngoài 0…1
#define HTByte(x) ((uint32_t)lround(MIN(MAX(x, 0), 1) * 255))
    return HTByte(r) << 16 | HTByte(g) << 8 | HTByte(b);
}

BOOL HTIsDarkColor(UIColor *color) { return HTDarkRGB(HTRGB(color)); }

void HTSetCustomColor(UIColor *color) {
    [NSUserDefaults.standardUserDefaults setInteger:HTRGB(color) forKey:kCustomKey];
    HTSetTone(HTCustomTone);
}

static uint32_t HTCustomRGB(void) {
    NSNumber *n = [NSUserDefaults.standardUserDefaults objectForKey:kCustomKey];
    return [n isKindOfClass:NSNumber.class] ? n.unsignedIntValue & 0xFFFFFF : 0x2F4A6D;
}

UIColor *HTCustomColor(void) { return HTColor(HTCustomRGB()); }

#pragma mark -

/// Màu nền hoặc khối của tông đang chọn, cho chế độ sáng hoặc tối.
static uint32_t HTShade(BOOL dark, BOOL card) {
    NSInteger t = HTTone();
    if (t != HTCustomTone) return dark ? (card ? kTones[t].darkCard : kTones[t].dark) : (card ? kTones[t].lightCard : kTones[t].light);
    // Màu tự chọn dùng nguyên ở chế độ hợp với nó; chế độ còn lại dùng sắc nhạt hoặc đậm cùng màu.
    uint32_t c = HTCustomRGB();
    if (HTDarkRGB(c) != dark) c = dark ? HTMix(c, 0x000000, 0.78) : HTMix(c, 0xFFFFFF, 0.82);
    return card ? HTMix(c, 0xFFFFFF, dark ? 0.1 : 0.55) : c;
}

static UIColor *HTDynamic(uint32_t (^rgb)(BOOL dark)) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return HTColor(rgb(t.userInterfaceStyle == UIUserInterfaceStyleDark));
    }];
}

UIColor *HTBackground(BOOL grouped) {
    if (!HTTone()) return grouped ? UIColor.systemGroupedBackgroundColor : UIColor.systemBackgroundColor;
    return HTDynamic(^uint32_t(BOOL dark) { return HTShade(dark, NO); });
}

UIColor *HTCard(void) {
    if (!HTTone()) return UIColor.secondarySystemGroupedBackgroundColor;
    return HTDynamic(^uint32_t(BOOL dark) { return HTShade(dark, YES); });
}

UIColor *HTAccent(void) {
    return HTDynamic(^uint32_t(BOOL dark) {
        uint32_t blue = dark ? 0x0A84FF : 0x007AFF;
        BOOL clear = HTContrast(blue, HTShade(dark, NO)) >= 3 && HTContrast(blue, HTShade(dark, YES)) >= 2.6;
        return clear ? blue : dark ? 0xFFFFFF : 0x000000;
    });
}

UIColor *HTSecondary(void) {
    if (!HTTone()) return UIColor.secondaryLabelColor;
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return [UIColor colorWithWhite:t.userInterfaceStyle == UIUserInterfaceStyleDark ? 1 : 0 alpha:0.72];
    }];
}

UIImage *HTSwatch(UIColor *color) {
    UIImage *i = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24, 24)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        UIBezierPath *p = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 22, 22)];
        [color setFill];
        [p fill];
        [UIColor.systemGrayColor setStroke];
        [p stroke];
    }];
    return [i imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

UIImage *HTToneSwatch(NSInteger tone, UITraitCollection *traits) {
    BOOL dark = traits.userInterfaceStyle == UIUserInterfaceStyleDark;
    return HTSwatch(tone == HTCustomTone ? HTCustomColor() : HTColor(dark ? kTones[tone].dark : kTones[tone].light));
}

#pragma mark - Nền quanh khung khách

static NSString *const kGapKey = @"ZaloHTPN.gap";
static NSString *const kGapCustomKey = @"ZaloHTPN.gapCustom";
const NSInteger HTCustomGap = -1;
static const NSInteger kGapSame = 2; // liền màu với phần trên
static const struct { __unsafe_unretained NSString *name; uint32_t rgb; } kGaps[] = {
    {@"Xanh nhạt", 0xDBE8FA}, {@"Xanh đậm", 0x24446F}, {@"Liền màu phần trên", 0}, {@"Xám Messenger", 0xE9ECF0}, {@"Xanh ngọc", 0xD3EBE6}, {@"Kem", 0xF2E8D6},
};
const NSInteger HTGapCount = sizeof kGaps / sizeof *kGaps;

NSString *HTGapName(NSInteger gap) { return kGaps[gap].name; }

NSInteger HTGap(void) {
    NSInteger g = [NSUserDefaults.standardUserDefaults integerForKey:kGapKey];
    return g >= HTCustomGap && g < HTGapCount ? g : 0;
}

void HTSetGap(NSInteger gap) { [NSUserDefaults.standardUserDefaults setInteger:gap forKey:kGapKey]; }

void HTSetCustomGap(UIColor *color) {
    [NSUserDefaults.standardUserDefaults setInteger:HTRGB(color) forKey:kGapCustomKey];
    HTSetGap(HTCustomGap);
}

UIColor *HTGapColor(NSInteger gap) {
    if (gap == HTCustomGap) return HTColor((uint32_t)[NSUserDefaults.standardUserDefaults integerForKey:kGapCustomKey] & 0xFFFFFF);
    return gap == kGapSame ? HTBackground(NO) : HTColor(kGaps[gap].rgb);
}

#pragma mark - Màu khung khách

static NSString *const kFrameKey = @"ZaloHTPN.frame";
static NSString *const kFrameCustomKey = @"ZaloHTPN.frameCustom";
const NSInteger HTAutoFrame = 0;
const NSInteger HTCustomFrame = -1;
static const struct { __unsafe_unretained NSString *name; uint32_t rgb; } kFrames[] = {
    {@"Theo công tắc sáng tối", 0},
    {@"Tối dịu", 0x292B30}, {@"Xanh đêm", 0x1F2C40}, {@"Than ấm", 0x302B27}, {@"Xanh rêu", 0x22332B}, {@"Tím than", 0x2B2740},
    {@"Xám nhẹ", 0xD9DCE1}, {@"Xanh khói", 0xCBD7E8}, {@"Kem dịu", 0xE6DECF}, {@"Xanh ngọc nhạt", 0xCFE3DD}, {@"Hồng đất", 0xEAD6D3}, {@"Trắng", 0xFFFFFF},
};
const NSInteger HTFrameCount = sizeof kFrames / sizeof *kFrames;

NSString *HTFrameName(NSInteger frame) { return kFrames[frame].name; }

NSInteger HTFrame(void) {
    NSInteger f = [NSUserDefaults.standardUserDefaults integerForKey:kFrameKey];
    return f >= HTCustomFrame && f < HTFrameCount ? f : HTAutoFrame;
}

void HTSetFrame(NSInteger frame) { [NSUserDefaults.standardUserDefaults setInteger:frame forKey:kFrameKey]; }

void HTSetCustomFrame(UIColor *color) {
    [NSUserDefaults.standardUserDefaults setInteger:HTRGB(color) forKey:kFrameCustomKey];
    HTSetFrame(HTCustomFrame);
}

static uint32_t HTFrameRGB(NSInteger f) {
    if (f == HTCustomFrame) return (uint32_t)[NSUserDefaults.standardUserDefaults integerForKey:kFrameCustomKey] & 0xFFFFFF;
    if (f == HTAutoFrame) return HTStyle() == UIUserInterfaceStyleLight ? 0xFFFFFF : 0x292B30;
    return kFrames[f].rgb;
}

UIColor *HTFrameColor(NSInteger frame) { return HTColor(HTFrameRGB(frame)); }

UIColor *HTFrameInk(HTInk part) {
    uint32_t c = HTFrameRGB(HTFrame());
    BOOL dark = HTDarkRGB(c);
    uint32_t ink = dark ? 0xF6F7F9 : 0x0B0D10, tint;
    BOOL call = part == HTInkCall || part == HTInkCallFill;
    if (dark) tint = call ? 0x4FD388 : 0x6DB3FF;
    else if (call) tint = HTContrast(c, 0x23894B) >= 5 ? 0x23894B : 0x17673A;
    else tint = HTContrast(c, 0x1769D6) >= 5 ? 0x1769D6 : 0x0F55B3;
    if (HTContrast(c, tint) < 3) tint = ink; // màu tự chọn có thể trùng màu nút
    switch (part) {
        case HTInkFill: return HTColor(c);
        case HTInkPressed: return HTColor(HTMix(c, ink, 0.09));
        case HTInkBorder: return HTColor(HTMix(c, ink, dark ? 0.1 : 0.14));
        case HTInkPhoto: return HTColor(HTMix(c, ink, 0.12));
        case HTInkName: return HTColor(ink);
        case HTInkNote: return HTColor(HTMix(c, ink, 0.86));
        case HTInkDetail: return HTColor(HTMix(c, ink, 0.68));
        case HTInkCall: case HTInkChat: break;
        case HTInkCallFill: case HTInkChatFill: return HTColor(HTMix(c, tint, dark ? 0.17 : 0.13));
    }
    return HTColor(tint);
}

#pragma mark - Bộ màu có sẵn

// gap -2: liền màu phần trên.
static const struct { __unsafe_unretained NSString *name; uint32_t top; int64_t gap; uint32_t frame; BOOL dark; } kPresets[] = {
    {@"Đen, xám than", 0x000000, -2, 0x1C1C1E, YES},
    {@"Đen nhẹ, xám vừa", 0x111113, -2, 0x29292C, YES},
    {@"Xám than, xám khói", 0x1C1C1E, -2, 0x363639, YES},
    {@"Xanh đêm", 0x111927, -2, 0x1F2C40, YES},
    {@"Trên tối, danh sách sáng", 0x17181B, 0xE9ECF0, 0xFFFFFF, YES},
    {@"Trên tối, danh sách xám nhẹ", 0x17181B, 0xB9BEC7, 0xE4E7EC, YES},
    {@"Sáng trắng", 0xF0F2F5, -2, 0xFFFFFF, NO},
};
const NSInteger HTPresetCount = sizeof kPresets / sizeof *kPresets;

NSString *HTPresetName(NSInteger preset) { return kPresets[preset].name; }

/// Nửa trên là màu phần trên, nửa dưới là màu khung.
UIImage *HTPresetSwatch(NSInteger preset) {
    UIImage *i = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24, 24)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(1, 1, 22, 22) cornerRadius:6];
        CGContextSaveGState(c.CGContext);
        [p addClip];
        [HTColor(kPresets[preset].top) setFill];
        UIRectFill(CGRectMake(0, 0, 24, 12));
        [HTColor(kPresets[preset].frame) setFill];
        UIRectFill(CGRectMake(0, 12, 24, 12));
        CGContextRestoreGState(c.CGContext);
        [UIColor.systemGrayColor setStroke];
        [p stroke];
    }];
    return [i imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

void HTApplyPreset(NSInteger preset, UIWindow *window) {
    if (kPresets[preset].dark) HTSetCustomColor(HTColor(kPresets[preset].top));
    else HTSetTone(1); // cùng màu, và khối trong thẻ khách là trắng hẳn
    if (kPresets[preset].gap == -2) HTSetGap(kGapSame);
    else HTSetCustomGap(HTColor((uint32_t)kPresets[preset].gap));
    HTSetCustomFrame(HTColor(kPresets[preset].frame));
    HTSetDark(kPresets[preset].dark, window);
}

void HTApplyLook(UINavigationController *nav) {
    UINavigationBarAppearance *look = [UINavigationBarAppearance new];
    [look configureWithOpaqueBackground];
    look.backgroundColor = HTBackground(NO);
    look.shadowColor = UIColor.clearColor;
    look.titleTextAttributes = @{NSForegroundColorAttributeName: UIColor.labelColor};
    UINavigationBar *bar = nav.navigationBar;
    bar.standardAppearance = bar.compactAppearance = bar.scrollEdgeAppearance = look;
    bar.tintColor = HTAccent();
    bar.prefersLargeTitles = NO; // Zalo bật chữ tiêu đề to cho mọi màn hình, chiếm chỗ của danh sách
}
