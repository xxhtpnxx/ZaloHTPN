#import "HTUI.h"

static NSString *const kToneKey = @"ZaloHTPN.tone";

// Mỗi tông có hai cặp nền/khối: cho chế độ sáng và chế độ tối. Tông 0 dùng màu gốc của iOS.
static const struct { __unsafe_unretained NSString *name; uint32_t light, lightCard, dark, darkCard; } kTones[] = {
    {@"Gốc (trắng, đen)", 0xFFFFFF, 0xFFFFFF, 0x000000, 0x1C1C1E},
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
    return t >= 0 && t < HTToneCount ? t : 1;
}

void HTSetTone(NSInteger tone) { [NSUserDefaults.standardUserDefaults setInteger:tone forKey:kToneKey]; }

static UIColor *HTPair(uint32_t light, uint32_t dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return HTColor(t.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light);
    }];
}

UIColor *HTBackground(BOOL grouped) {
    NSInteger t = HTTone();
    if (!t) return grouped ? UIColor.systemGroupedBackgroundColor : UIColor.systemBackgroundColor;
    return HTPair(kTones[t].light, kTones[t].dark);
}

UIColor *HTCard(void) {
    NSInteger t = HTTone();
    return t ? HTPair(kTones[t].lightCard, kTones[t].darkCard) : UIColor.secondarySystemGroupedBackgroundColor;
}

UIImage *HTToneSwatch(NSInteger tone, UITraitCollection *traits) {
    BOOL dark = traits.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIImage *i = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24, 24)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        UIBezierPath *p = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 22, 22)];
        [HTColor(dark ? kTones[tone].dark : kTones[tone].light) setFill];
        [p fill];
        [UIColor.systemGrayColor setStroke];
        [p stroke];
    }];
    return [i imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

void HTApplyLook(UINavigationController *nav) {
    UINavigationBarAppearance *look = [UINavigationBarAppearance new];
    [look configureWithOpaqueBackground];
    look.backgroundColor = HTBackground(NO);
    look.shadowColor = UIColor.clearColor;
    look.titleTextAttributes = @{NSForegroundColorAttributeName: UIColor.labelColor};
    UINavigationBar *bar = nav.navigationBar;
    bar.standardAppearance = bar.compactAppearance = bar.scrollEdgeAppearance = look;
    bar.tintColor = UIColor.systemBlueColor;
}
