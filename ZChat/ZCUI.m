#import "ZCUI.h"
#import "ZCUtil.h"

NSString * const ZCThemeDidChangeNotification = @"ZCThemeDidChange";
static NSString * const kZCDarkModeDefaultsKey = @"zchat.settings.darkMode";

BOOL ZCIsFlatStyle(void) {
    static BOOL flat = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        flat = [[[UIDevice currentDevice] systemVersion] floatValue] >= 7.0;
    });
    return flat;
}

BOOL ZCIsDarkModeEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kZCDarkModeDefaultsKey];
}

void ZCSetDarkModeEnabled(BOOL enabled) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults boolForKey:kZCDarkModeDefaultsKey] == enabled) {
        return;
    }
    [defaults setBool:enabled forKey:kZCDarkModeDefaultsKey];
    [defaults synchronize];
    void (^post)(void) = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:ZCThemeDidChangeNotification object:nil];
    };
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), post);
        return;
    }
    // 主题切换时对窗口做一次交叉淡入，避免深/浅色瞬间硬切。
    UIWindow *window = [UIApplication sharedApplication].keyWindow;
    if (window) {
        [UIView transitionWithView:window
                          duration:0.22
                           options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                        animations:post
                        completion:nil];
    } else {
        post();
    }
}

static NSString * const kZCMessageNotificationDefaultsKey = @"zchat.settings.messageNotification";

BOOL ZCMessageNotificationsEnabled(void) {
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kZCMessageNotificationDefaultsKey] == nil) {
        return YES; // 默认开启
    }
    return [[NSUserDefaults standardUserDefaults] boolForKey:kZCMessageNotificationDefaultsKey];
}

void ZCSetMessageNotificationsEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kZCMessageNotificationDefaultsKey];
}

UIColor *ZCColorFromHex(unsigned int hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:1.0];
}

static NSCache *ZCUIResourceCache(void) {
    static NSCache *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 32;
    });
    return cache;
}

static UIColor *ZCPatternColor(unsigned int baseHex, unsigned int lineHex) {
    NSString *key = [NSString stringWithFormat:@"pattern-%06x-%06x", baseHex, lineHex];
    UIColor *cached = [ZCUIResourceCache() objectForKey:key];
    if (cached) return cached;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(8.0, 8.0), YES, 1.0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    [ZCColorFromHex(baseHex) setFill];
    CGContextFillRect(context, CGRectMake(0, 0, 8.0, 8.0));
    [ZCColorFromHex(lineHex) setFill];
    CGContextFillRect(context, CGRectMake(0, 0, 1.0, 8.0));
    UIImage *pattern = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    UIColor *color = [UIColor colorWithPatternImage:pattern];
    if (color) [ZCUIResourceCache() setObject:color forKey:key];
    return color;
}

UIColor *ZCPrimaryBlueColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x4A9BFF : 0x2E7CF6);
}

// 顶栏标题颜色：iOS 5/6 黑色拟物顶栏恒白字；iOS 7+ 系统顶栏浅色黑字 / 深色白字
UIColor *ZCNavigationBarTitleColor(void) {
    if (!ZCIsFlatStyle()) {
        return [UIColor whiteColor];
    }
    return ZCTextColor();
}

// 状态栏文字：iOS 5/6 顶栏恒黑 -> 白色文字；iOS 7+ 浅色模式默认深色、深色模式白色
void ZCApplyStatusBarAppearance(void) {
    UIApplication *app = [UIApplication sharedApplication];
    if (![app respondsToSelector:@selector(setStatusBarStyle:)]) {
        return;
    }
    UIStatusBarStyle style;
    if (!ZCIsFlatStyle()) {
        style = UIStatusBarStyleBlackOpaque;
    } else {
        style = ZCIsDarkModeEnabled() ? UIStatusBarStyleLightContent : UIStatusBarStyleDefault;
    }
    if (app.statusBarStyle != style) {
        [app setStatusBarStyle:style];
    }
}

UIColor *ZCLightBackgroundColor(void) {
    BOOL dark = ZCIsDarkModeEnabled();
    if (ZCIsFlatStyle()) {
        return ZCColorFromHex(dark ? 0x121214 : 0xEFEFF4);
    }
    if (dark) {
        return ZCPatternColor(0x151517, 0x1D1D20);
    }
    return ZCPatternColor(0xECEDEF, 0xE4E6E9);
}

UIColor *ZCTextColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0xF2F2F7 : 0x1C1C1E);
}

UIColor *ZCMutedTextColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x98989F : 0x8E8E93);
}

UIColor *ZCOnlineGreenColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x30D158 : 0x35C759);
}

UIColor *ZCWarningRedColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0xFF453A : 0xFF3B30);
}

UIColor *ZCSurfaceColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x2C2C2E : 0xFFFFFF);
}

UIColor *ZCSeparatorColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x3A3A3C : 0xD9DDE4);
}

UIColor *ZCInputBarColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x1C1C1E : 0xF7F8FA);
}

UIColor *ZCBannerBackgroundColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x3A3218 : 0xFFF4CE);
}

UIColor *ZCBannerTextColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0xFFD60A : 0x7A5A00);
}

UIColor *ZCBubbleIncomingColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x2C2C2E : 0xFFFFFF);
}

UIColor *ZCBubbleBorderColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x3A3A3C : 0xD9DDE4);
}

UIColor *ZCBubbleRecalledColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x3A3A3C : 0xE2E5EA);
}

unsigned int ZCShadedHex(unsigned int hex, NSInteger delta) {
    NSInteger r = ((hex >> 16) & 0xFF) + delta;
    NSInteger g = ((hex >> 8) & 0xFF) + delta;
    NSInteger b = (hex & 0xFF) + delta;
    r = MAX(0, MIN(255, r));
    g = MAX(0, MIN(255, g));
    b = MAX(0, MIN(255, b));
    return (unsigned int)((r << 16) | (g << 8) | b);
}

// iOS 6 风格拟物渐变条：基础纵向渐变 + 上半部高光（gloss）+ 顶部亮线 + 底部暗线。
UIImage *ZCGlossyGradientImage(unsigned int topHex, unsigned int bottomHex, CGFloat height) {
    NSString *cacheKey = [NSString stringWithFormat:@"gradient-%06x-%06x-%.1f", topHex, bottomHex, height];
    UIImage *cached = [ZCUIResourceCache() objectForKey:cacheKey];
    if (cached) return cached;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(1.0, height), YES, 1.0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();

    NSArray *baseColors = @[(__bridge id)ZCColorFromHex(topHex).CGColor,
                            (__bridge id)ZCColorFromHex(bottomHex).CGColor];
    CGFloat locations[2] = {0.0, 1.0};
    CGGradientRef base = CGGradientCreateWithColors(colorSpace, (__bridge CFArrayRef)baseColors, locations);
    if (base) {
        CGContextDrawLinearGradient(context, base, CGPointMake(0, 0), CGPointMake(0, height), 0);
        CGGradientRelease(base);
    }

    // 上半部高光，模拟 iOS 6 导航栏的玻璃质感
    CGFloat glossHeight = floor(height * 0.55);
    UIColor *glossTop = [UIColor colorWithWhite:1.0 alpha:0.30];
    UIColor *glossBottom = [UIColor colorWithWhite:1.0 alpha:0.04];
    NSArray *glossColors = @[(__bridge id)glossTop.CGColor, (__bridge id)glossBottom.CGColor];
    CGGradientRef gloss = CGGradientCreateWithColors(colorSpace, (__bridge CFArrayRef)glossColors, locations);
    if (gloss) {
        CGContextDrawLinearGradient(context, gloss, CGPointMake(0, 0), CGPointMake(0, glossHeight), 0);
        CGGradientRelease(gloss);
    }
    CGColorSpaceRelease(colorSpace);

    // 顶部 1px 亮线 + 底部 1px 暗线，增强边缘立体感
    [[UIColor colorWithWhite:1.0 alpha:0.45] setFill];
    CGContextFillRect(context, CGRectMake(0, 0, 1.0, 1.0));
    [[UIColor colorWithWhite:0.0 alpha:0.28] setFill];
    CGContextFillRect(context, CGRectMake(0, height - 1.0, 1.0, 1.0));

    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!image) {
        return nil;
    }
    UIImage *result = nil;
    if ([image respondsToSelector:@selector(resizableImageWithCapInsets:resizingMode:)]) {
        result = [image resizableImageWithCapInsets:UIEdgeInsetsZero resizingMode:UIImageResizingModeStretch];
    } else {
        result = [image stretchableImageWithLeftCapWidth:0 topCapHeight:0];
    }
    if (result) [ZCUIResourceCache() setObject:result forKey:cacheKey];
    return result;
}

UIImage *ZCInsetFieldBackgroundImageForCapsule(BOOL capsule) {
    BOOL dark = ZCIsDarkModeEnabled();
    CGFloat radius = capsule ? 13.0 : 6.0;
    CGSize size = CGSizeMake(36.0, 28.0);
    CGFloat cap = capsule ? 13.0 : 10.0;
    NSString *cacheKey = [NSString stringWithFormat:@"inset-field-%d-%d", dark ? 1 : 0, capsule ? 1 : 0];
    UIImage *cached = [ZCUIResourceCache() objectForKey:cacheKey];
    if (cached) return cached;

    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGRect rect = CGRectMake(0.5, 0.5, size.width - 1.0, size.height - 1.0);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
    [ZCColorFromHex(dark ? 0x1C1C1E : 0xFFFFFF) setFill];
    [path fill];

    CGContextSaveGState(context);
    [path addClip];
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    UIColor *shadowTop = [UIColor colorWithWhite:0.0 alpha:dark ? 0.28 : 0.08];
    UIColor *shadowBottom = [UIColor colorWithWhite:0.0 alpha:0.0];
    NSArray *colors = @[(__bridge id)shadowTop.CGColor, (__bridge id)shadowBottom.CGColor];
    CGFloat locations[2] = {0.0, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColors(colorSpace, (__bridge CFArrayRef)colors, locations);
    if (gradient) {
        CGContextDrawLinearGradient(context, gradient, CGPointMake(0, 0), CGPointMake(0, 4.0), 0);
        CGGradientRelease(gradient);
    }
    CGColorSpaceRelease(colorSpace);
    // A fine upper highlight keeps the capsule recognisably skeuomorphic.
    [[UIColor colorWithWhite:1.0 alpha:dark ? 0.08 : 0.55] setFill];
    CGContextFillRect(context, CGRectMake(radius, 1.0, size.width - radius * 2.0, 0.5));
    CGContextRestoreGState(context);

    [ZCColorFromHex(dark ? 0x3A3A3C : 0xB9BEC7) setStroke];
    path.lineWidth = 1.0;
    [path stroke];

    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!image) return nil;
    UIImage *result = nil;
    if ([image respondsToSelector:@selector(resizableImageWithCapInsets:resizingMode:)]) {
        result = [image resizableImageWithCapInsets:UIEdgeInsetsMake(cap, cap, cap, cap)
                                       resizingMode:UIImageResizingModeStretch];
    } else {
        result = [image stretchableImageWithLeftCapWidth:(NSInteger)cap topCapHeight:(NSInteger)cap];
    }
    if (result) [ZCUIResourceCache() setObject:result forKey:cacheKey];
    return result;
}

UIImage *ZCInsetFieldBackgroundImage(void) {
    return ZCInsetFieldBackgroundImageForCapsule(NO);
}

UIImage *ZCSkeuoRoundedGradientImage(unsigned int topHex, unsigned int bottomHex, CGFloat height, CGFloat radius) {
    NSString *cacheKey = [NSString stringWithFormat:@"skeuo-rnd-%06x-%06x-%.1f-%.1f", topHex, bottomHex, height, radius];
    UIImage *cached = [ZCUIResourceCache() objectForKey:cacheKey];
    if (cached) return cached;
    CGFloat width = radius * 2.0 + 6.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(width, height), NO, 0.0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGRect rect = CGRectMake(0.5, 0.5, width - 1.0, height - 1.0);
    UIBezierPath *clipPath = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
    CGContextSaveGState(context);
    [clipPath addClip];
    UIImage *grad = ZCGlossyGradientImage(topHex, bottomHex, height);
    [grad drawInRect:CGRectMake(0.0, 0.0, width, height)];
    CGContextRestoreGState(context);

    UIBezierPath *strokePath = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
    strokePath.lineWidth = 1.0;
    [[UIColor colorWithWhite:1.0 alpha:0.38] setStroke];
    [strokePath stroke];

    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!image) return nil;
    CGFloat cap = floor(radius);
    UIImage *result = nil;
    if ([image respondsToSelector:@selector(resizableImageWithCapInsets:resizingMode:)]) {
        result = [image resizableImageWithCapInsets:UIEdgeInsetsMake(cap, cap, cap, cap) resizingMode:UIImageResizingModeStretch];
    } else {
        result = [image stretchableImageWithLeftCapWidth:(NSInteger)cap topCapHeight:(NSInteger)cap];
    }
    if (result) [ZCUIResourceCache() setObject:result forKey:cacheKey];
    return result;
}

UIImage *ZCSkeuoCardBackgroundImage(void) {
    NSString *key = ZCIsDarkModeEnabled() ? @"skeuo-card-dark" : @"skeuo-card-light";
    UIImage *cached = [ZCUIResourceCache() objectForKey:key];
    if (cached) return cached;
    BOOL dark = ZCIsDarkModeEnabled();
    CGFloat size = 32.0, radius = 9.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGRect rect = CGRectMake(0.5, 0.5, size - 1.0, size - 1.0);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
    CGContextSaveGState(context);
    [path addClip];
    unsigned int topHex = dark ? 0x323236 : 0xFFFFFF;
    unsigned int bottomHex = dark ? 0x26262A : 0xF1F3F7;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[(__bridge id)ZCColorFromHex(topHex).CGColor, (__bridge id)ZCColorFromHex(bottomHex).CGColor];
    CGFloat locs[2] = {0.0, 1.0};
    CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, locs);
    if (grad) {
        CGContextDrawLinearGradient(context, grad, CGPointMake(0, 0), CGPointMake(0, size), 0);
        CGGradientRelease(grad);
    }
    CGColorSpaceRelease(cs);
    [[UIColor colorWithWhite:1.0 alpha:dark ? 0.10 : 0.85] setFill];
    CGContextFillRect(context, CGRectMake(2, 1, size - 4, 1));
    CGContextRestoreGState(context);
    [ZCColorFromHex(dark ? 0x4A4A50 : 0xB7BDC8) setStroke];
    path.lineWidth = 1.0;
    [path stroke];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!image) return nil;
    UIImage *result = nil;
    if ([image respondsToSelector:@selector(resizableImageWithCapInsets:resizingMode:)]) {
        result = [image resizableImageWithCapInsets:UIEdgeInsetsMake(12, 12, 12, 12) resizingMode:UIImageResizingModeStretch];
    } else {
        result = [image stretchableImageWithLeftCapWidth:12 topCapHeight:12];
    }
    if (result) [ZCUIResourceCache() setObject:result forKey:key];
    return result;
}

void ZCStyleSkeuoButton(UIButton *button, unsigned int baseHex, BOOL lightText) {
    if (!button) return;
    button.backgroundColor = [UIColor clearColor];
    button.layer.cornerRadius = 6.0;
    button.layer.masksToBounds = YES;
    button.layer.borderWidth = 0.5;
    button.layer.borderColor = [ZCColorFromHex(ZCShadedHex(baseHex, -46)) CGColor];
    UIImage *normal = ZCSkeuoRoundedGradientImage(ZCShadedHex(baseHex, 28), ZCShadedHex(baseHex, -16), 30.0, 6.0);
    UIImage *pressed = ZCSkeuoRoundedGradientImage(ZCShadedHex(baseHex, -10), ZCShadedHex(baseHex, -28), 30.0, 6.0);
    [button setBackgroundImage:normal forState:UIControlStateNormal];
    [button setBackgroundImage:pressed forState:UIControlStateHighlighted];
    [button setBackgroundImage:pressed forState:UIControlStateSelected];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    button.titleLabel.shadowOffset = CGSizeMake(0, 1.0);
    CGFloat r = ((baseHex >> 16) & 0xFF), g = ((baseHex >> 8) & 0xFF), b = (baseHex & 0xFF);
    CGFloat luma = (r * 299.0 + g * 587.0 + b * 114.0) / 1000.0;
    if (lightText || luma < 120.0) {
        [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        button.titleLabel.shadowColor = [UIColor colorWithWhite:0.0 alpha:0.35];
    } else {
        [button setTitleColor:ZCColorFromHex(0x222428) forState:UIControlStateNormal];
        button.titleLabel.shadowColor = [UIColor colorWithWhite:1.0 alpha:0.75];
    }
}

UIImage *ZCInputBarBackgroundImage(void) {
    BOOL dark = ZCIsDarkModeEnabled();
    CGFloat height = 46.0;
    unsigned int topHex = dark ? 0x2E2E32 : 0xF7F8FA;
    unsigned int bottomHex = dark ? 0x141416 : 0xD8DDE5;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(1.0, height), YES, 0.0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[(__bridge id)ZCColorFromHex(topHex).CGColor,
                        (__bridge id)ZCColorFromHex(bottomHex).CGColor];
    CGFloat locations[2] = {0.0, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColors(colorSpace, (__bridge CFArrayRef)colors, locations);
    if (gradient) {
        CGContextDrawLinearGradient(context, gradient, CGPointMake(0, 0), CGPointMake(0, height), 0);
        CGGradientRelease(gradient);
    }
    CGColorSpaceRelease(colorSpace);
    // 极细的顶部亮线和底部暗线，保持 iOS 6 的金属质感，但不叠加半透明高光遮罩
    [[UIColor colorWithWhite:1.0 alpha:dark ? 0.10 : 0.65] setFill];
    CGContextFillRect(context, CGRectMake(0, 0, 1.0, 1.0));
    [[UIColor colorWithWhite:0.0 alpha:dark ? 0.45 : 0.16] setFill];
    CGContextFillRect(context, CGRectMake(0, height - 1.0, 1.0, 1.0));
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!image) {
        return nil;
    }
    if ([image respondsToSelector:@selector(resizableImageWithCapInsets:resizingMode:)]) {
        return [image resizableImageWithCapInsets:UIEdgeInsetsZero resizingMode:UIImageResizingModeStretch];
    }
    return [image stretchableImageWithLeftCapWidth:0 topCapHeight:0];
}

UIImage *ZCTintedImage(UIImage *image, UIColor *color) {
    if (!image || !color) {
        return image;
    }
    UIGraphicsBeginImageContextWithOptions(image.size, NO, image.scale);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGRect rect = CGRectMake(0, 0, image.size.width, image.size.height);
    CGContextTranslateCTM(context, 0, image.size.height);
    CGContextScaleCTM(context, 1.0, -1.0);
    CGContextDrawImage(context, rect, image.CGImage);
    CGContextSetBlendMode(context, kCGBlendModeSourceIn);
    [color setFill];
    CGContextFillRect(context, rect);
    UIImage *tinted = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return tinted ?: image;
}

void ZCApplySkeuoCellAppearance(UITableViewCell *cell) {
    if (!cell || ZCIsFlatStyle()) {
        return;
    }
    // 选中背景：经典蓝色渐变
    UIImage *selection = ZCGlossyGradientImage(0x3D8BFD, 0x1565E8, 48.0);
    UIImageView *selected = [[UIImageView alloc] initWithFrame:cell.bounds];
    selected.image = selection;
    cell.selectedBackgroundView = selected;

    // 顶部亮线 + 底部暗线（幂等，重复调用不重复添加）
    if (![cell.contentView viewWithTag:9201]) {
        UIView *topLine = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cell.contentView.bounds.size.width, 1.0)];
        topLine.tag = 9201;
        topLine.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        topLine.backgroundColor = [UIColor colorWithWhite:1.0 alpha:ZCIsDarkModeEnabled() ? 0.08 : 0.65];
        [cell.contentView addSubview:topLine];
    }
    if (![cell.contentView viewWithTag:9202]) {
        UIView *bottomLine = [[UIView alloc] initWithFrame:CGRectMake(0, cell.contentView.bounds.size.height - 1.0,
                                                                     cell.contentView.bounds.size.width, 1.0)];
        bottomLine.tag = 9202;
        bottomLine.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
        bottomLine.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.06];
        [cell.contentView addSubview:bottomLine];
    }
}

void ZCApplyNavigationBarAppearance(UINavigationBar *bar) {
    if (!bar) {
        return;
    }
    BOOL flat = ZCIsFlatStyle();
    BOOL dark = ZCIsDarkModeEnabled();
    // 标题颜色：iOS 5/6 黑色拟物顶栏恒白字；iOS 7+ 系统顶栏浅色黑字 / 深色白字
    UIColor *titleColor = ZCNavigationBarTitleColor();
    if ([bar respondsToSelector:@selector(setTitleTextAttributes:)]) {
        // 不直接引用 NSForegroundColorAttributeName 全局符号（iOS 6+ 才导出），
        // 避免 iOS 5/4 启动时 dyld 非懒绑定失败导致启动即闪退；
        // 该常量的实际字符串值是 @"NSColor"（不是变量名），写错会导致标题颜色不生效。
        NSString *titleColorKey = flat ? @"NSColor" : UITextAttributeTextColor;
        [bar setTitleTextAttributes:@{ titleColorKey: titleColor }];
    }
    if (flat) {
        // iOS 7+：交还系统原生半透明顶栏，保留系统自带的毛玻璃（亚克力）效果
        bar.translucent = YES;
        bar.barStyle = dark ? UIBarStyleBlack : UIBarStyleDefault;
        if ([bar respondsToSelector:@selector(setBarTintColor:)]) {
            bar.barTintColor = nil;
        }
        if ([bar respondsToSelector:@selector(setTintColor:)]) {
            bar.tintColor = dark ? [UIColor whiteColor] : nil;
        }
    } else {
        // iOS 5/6：经典黑色拟物玻璃渐变顶栏（浅色 / 深色模式统一黑顶栏，参考 QQ1.0 / 微信2.5）
        bar.translucent = NO;
        bar.barStyle = UIBarStyleBlack;
        unsigned int baseHex = 0x2A2A2C;
        if ([bar respondsToSelector:@selector(setBackgroundImage:forBarMetrics:)]) {
            UIImage *background = ZCGlossyGradientImage(ZCShadedHex(baseHex, 42),
                                                         ZCShadedHex(baseHex, -28), 44.0);
            [bar setBackgroundImage:background forBarMetrics:UIBarMetricsDefault];
        }
        if ([bar respondsToSelector:@selector(setTintColor:)]) {
            bar.tintColor = nil; // 由 UIBarStyleBlack 生成系统深色拟物按钮（白字）
        }
        [bar setNeedsLayout];
        [bar setNeedsDisplay];
    }
    ZCApplyStatusBarAppearance();
}

void ZCApplyTabBarAppearance(UITabBar *tabBar) {
    if (!tabBar) {
        return;
    }
    BOOL flat = ZCIsFlatStyle();
    BOOL dark = ZCIsDarkModeEnabled();
    // UITabBar.tintColor is iOS 5.0+; on iOS 4 setting it throws
    // unrecognized selector when the main tab bar is first shown.
    if ([tabBar respondsToSelector:@selector(setTintColor:)]) {
        tabBar.tintColor = ZCPrimaryBlueColor();
    }
    if (flat) {
        // iOS 7+：交还系统原生半透明 TabBar，保留系统自带的毛玻璃（亚克力）效果
        if ([tabBar respondsToSelector:@selector(setTranslucent:)]) {
            tabBar.translucent = YES;
        }
        if ([tabBar respondsToSelector:@selector(setBarTintColor:)]) {
            tabBar.barTintColor = nil;
        }
        tabBar.barStyle = dark ? UIBarStyleBlack : UIBarStyleDefault;
    } else {
        if ([tabBar respondsToSelector:@selector(setBackgroundImage:)]) {
            tabBar.backgroundImage = ZCGlossyGradientImage(dark ? 0x262628 : 0x4B4B4E,
                                                       dark ? 0x0B0B0C : 0x1A1A1C,
                                                       49.0);
        }
        if ([tabBar respondsToSelector:@selector(setSelectedImageTintColor:)]) {
            tabBar.selectedImageTintColor = ZCPrimaryBlueColor();
        }
    }
}

void ZCApplyCardAppearance(UIView *view) {
    if (!view) {
        return;
    }
    view.backgroundColor = ZCSurfaceColor();
    view.layer.cornerRadius = 10.0;
    view.layer.masksToBounds = YES;
    if (ZCIsFlatStyle()) {
        view.layer.borderWidth = 0.0;
    } else {
        view.layer.borderWidth = 0.5;
        view.layer.borderColor = (ZCIsDarkModeEnabled() ? ZCSeparatorColor() : ZCColorFromHex(0xC6C9CE)).CGColor;
    }
}

void ZCConfigureViewControllerForBars(UIViewController *viewController) {
    if ([viewController respondsToSelector:@selector(setEdgesForExtendedLayout:)]) {
        viewController.edgesForExtendedLayout = UIRectEdgeNone;
    }
    if ([viewController respondsToSelector:@selector(setAutomaticallyAdjustsScrollViewInsets:)]) {
        viewController.automaticallyAdjustsScrollViewInsets = NO;
    }
}

// 老 iOS 上在弹窗收起动画期间立刻 show 新的 UIAlertView 容易触发 UIKit 内部异常闪退。
// 这里统一排队，前一个完全 dismiss 后再弹下一个。
@interface ZCAlertQueue : NSObject <UIAlertViewDelegate>
@property (nonatomic, strong) UIAlertView *currentAlert;
@property (nonatomic, strong) NSMutableArray *pendingAlerts;
@end

@implementation ZCAlertQueue

+ (instancetype)sharedQueue {
    static ZCAlertQueue *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ZCAlertQueue alloc] init];
        instance.pendingAlerts = [NSMutableArray array];
    });
    return instance;
}

- (void)enqueueTitle:(NSString *)title message:(NSString *)message {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self enqueueTitle:title message:message];
        });
        return;
    }
    NSDictionary *item = @{@"title": title ?: @"", @"message": message ?: @""};
    if (self.currentAlert) {
        if ([self.currentAlert.title isEqualToString:item[@"title"]] &&
            [self.currentAlert.message isEqualToString:item[@"message"]]) {
            return;
        }
        if (self.pendingAlerts.count >= 4) {
            [self.pendingAlerts removeObjectAtIndex:0];
        }
        [self.pendingAlerts addObject:item];
        return;
    }
    [self showAlertItem:item];
}

- (void)showAlertItem:(NSDictionary *)item {
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:item[@"title"]
                                                    message:item[@"message"]
                                                   delegate:self
                                          cancelButtonTitle:@"好"
                                          otherButtonTitles:nil];
    self.currentAlert = alert;
    [alert show];
}

- (void)alertView:(UIAlertView *)alertView didDismissWithButtonIndex:(NSInteger)buttonIndex {
    if (alertView != self.currentAlert) {
        return;
    }
    self.currentAlert = nil;
    if (self.pendingAlerts.count > 0) {
        NSDictionary *next = self.pendingAlerts[0];
        [self.pendingAlerts removeObjectAtIndex:0];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showAlertItem:next];
        });
    }
}

@end

void ZCShowAlert(NSString *title, NSString *message) {
    [[ZCAlertQueue sharedQueue] enqueueTitle:title message:message];
}

NSString *ZCInitialForName(NSString *name) {
    if (name.length == 0) {
        return @"?";
    }
    NSRange range = [name rangeOfComposedCharacterSequenceAtIndex:0];
    NSString *first = [name substringWithRange:range];
    return [first uppercaseString];
}

UIColor *ZCAvatarColorForName(NSString *name) {
    static const unsigned int colors[] = {
        0x4A90E2, 0x50C878, 0xFF9500, 0x9B59B6, 0xE85D75, 0x2BB3C0, 0xF5A623, 0x6677CC
    };
    uint64_t hash = 1469598103934665603ULL;
    NSData *data = [name dataUsingEncoding:NSUTF8StringEncoding];
    const unsigned char *bytes = (const unsigned char *)data.bytes;
    for (NSUInteger i = 0; i < data.length; i++) {
        hash ^= (uint64_t)bytes[i];
        hash *= 1099511628211ULL;
    }
    unsigned int index = (unsigned int)(hash % (sizeof(colors) / sizeof(colors[0])));
    return ZCColorFromHex(colors[index]);
}

@interface ZCHUD ()
@property (nonatomic, strong) UIView *overlay;
@property (nonatomic, assign) NSUInteger generation;
@end

@implementation ZCHUD

+ (ZCHUD *)shared {
    static ZCHUD *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ZCHUD alloc] init];
    });
    return instance;
}

+ (void)showWithText:(NSString *)text {
    dispatch_async(dispatch_get_main_queue(), ^{
        ZCHUD *hud = [self shared];
        UIWindow *window = [UIApplication sharedApplication].keyWindow;
        if (!window) {
            return;
        }
        [hud hideInternal];
        UIView *overlay = [[UIView alloc] initWithFrame:window.bounds];
        overlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.12];
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

        UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 150, 96)];
        box.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.78];
        box.layer.cornerRadius = 10.0;
        box.center = CGPointMake(overlay.bounds.size.width / 2.0, overlay.bounds.size.height / 2.0);
        box.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                               UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;

        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
        spinner.center = CGPointMake(box.bounds.size.width / 2.0, 36.0);
        [spinner startAnimating];
        [box addSubview:spinner];

        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(8, 64, box.bounds.size.width - 16, 22)];
        label.backgroundColor = [UIColor clearColor];
        label.textColor = [UIColor whiteColor];
        label.font = [UIFont systemFontOfSize:13.0];
        label.textAlignment = NSTextAlignmentCenter;
        label.text = text ?: @"处理中…";
        [box addSubview:label];

        [overlay addSubview:box];
        [window addSubview:overlay];
        hud.overlay = overlay;

        // 轻量入场：淡入 + 轻微放大回弹
        overlay.alpha = 0.0;
        box.transform = CGAffineTransformMakeScale(0.92, 0.92);
        [UIView animateWithDuration:0.16
                              delay:0.0
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                         animations:^{
                             overlay.alpha = 1.0;
                             box.transform = CGAffineTransformIdentity;
                         }
                         completion:nil];
    });
}

+ (void)showToastWithText:(NSString *)text {
    dispatch_async(dispatch_get_main_queue(), ^{
        ZCHUD *hud = [self shared];
        UIWindow *window = [UIApplication sharedApplication].keyWindow;
        if (!window) {
            return;
        }
        [hud hideInternal];

        UIView *overlay = [[UIView alloc] initWithFrame:window.bounds];
        overlay.backgroundColor = [UIColor clearColor];
        overlay.userInteractionEnabled = NO; // 轻提示不阻挡操作
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

        UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 132, 44)];
        box.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.78];
        box.layer.cornerRadius = 8.0;
        box.center = CGPointMake(overlay.bounds.size.width / 2.0, overlay.bounds.size.height / 2.0);
        box.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                               UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;

        NSString *toastText = text ?: @"";
        UIFont *toastFont = [UIFont systemFontOfSize:14.0];
        CGFloat maxTextW = MAX(120.0, overlay.bounds.size.width - 100.0);
        CGSize textSize = [toastText sizeWithFont:toastFont
                                constrainedToSize:CGSizeMake(maxTextW, CGFLOAT_MAX)
                                    lineBreakMode:NSLineBreakByWordWrapping];
        CGFloat boxW = MAX(120.0, MIN(overlay.bounds.size.width - 48.0, ceil(textSize.width) + 28.0));
        CGFloat boxH = MAX(44.0, ceil(textSize.height) + 20.0);
        box.frame = CGRectMake(0, 0, boxW, boxH);
        box.center = CGPointMake(overlay.bounds.size.width / 2.0, overlay.bounds.size.height / 2.0);

        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, boxW - 28, boxH - 20)];
        label.backgroundColor = [UIColor clearColor];
        label.textColor = [UIColor whiteColor];
        label.font = toastFont;
        label.numberOfLines = 0;
        label.lineBreakMode = NSLineBreakByWordWrapping;
        label.textAlignment = NSTextAlignmentCenter;
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        label.text = toastText;
        [box addSubview:label];

        [overlay addSubview:box];
        overlay.alpha = 0.0;
        box.transform = CGAffineTransformMakeScale(0.9, 0.9);
        [window addSubview:overlay];
        hud.overlay = overlay;
        hud.generation += 1;
        NSUInteger generation = hud.generation;

        [UIView animateWithDuration:0.16
                              delay:0.0
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                         animations:^{
                             overlay.alpha = 1.0;
                             box.transform = CGAffineTransformIdentity;
                         }
                         completion:nil];

        // 1.4 秒后自动消失；期间若有新的 HUD 覆盖，则由代次判断避免误隐藏
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            ZCHUD *current = [self shared];
            if (current.generation == generation && current.overlay == overlay) {
                [UIView animateWithDuration:0.2 animations:^{
                    overlay.alpha = 0.0;
                } completion:^(BOOL finished) {
                    if (current.overlay == overlay) {
                        [current hideInternal];
                    } else {
                        [overlay removeFromSuperview];
                    }
                }];
            }
        });
    });
}

+ (void)hide {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[self shared] hideInternal];
    });
}

- (void)hideInternal {
    if (self.overlay) {
        [self.overlay removeFromSuperview];
        self.overlay = nil;
    }
}

@end
