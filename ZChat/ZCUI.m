#import "ZCUI.h"
#import "ZCUtil.h"

NSString * const ZCThemeDidChangeNotification = @"ZCThemeDidChange";
static NSString * const kZCDarkModeDefaultsKey = @"zchat.settings.darkMode";

BOOL ZCIsFlatStyle(void) {
    return [[[UIDevice currentDevice] systemVersion] floatValue] >= 7.0;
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
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCThemeDidChangeNotification object:nil];
}

UIColor *ZCColorFromHex(unsigned int hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:1.0];
}

static UIColor *ZCPatternColor(unsigned int baseHex, unsigned int lineHex) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(8.0, 8.0), YES, 1.0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    [ZCColorFromHex(baseHex) setFill];
    CGContextFillRect(context, CGRectMake(0, 0, 8.0, 8.0));
    [ZCColorFromHex(lineHex) setFill];
    CGContextFillRect(context, CGRectMake(0, 0, 1.0, 8.0));
    UIImage *pattern = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [UIColor colorWithPatternImage:pattern];
}

UIColor *ZCPrimaryBlueColor(void) {
    return ZCColorFromHex(ZCIsDarkModeEnabled() ? 0x4A9BFF : 0x2E7CF6);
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

static UIImage *ZCStretchableGradientImage(unsigned int topHex, unsigned int bottomHex, CGFloat height) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(1.0, height), YES, 1.0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[(__bridge id)ZCColorFromHex(topHex).CGColor, (__bridge id)ZCColorFromHex(bottomHex).CGColor];
    CGFloat locations[2] = {0.0, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColors(colorSpace, (__bridge CFArrayRef)colors, locations);
    if (gradient) {
        CGContextDrawLinearGradient(context, gradient, CGPointMake(0, 0), CGPointMake(0, height), 0);
        CGGradientRelease(gradient);
    }
    CGColorSpaceRelease(colorSpace);
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!image) {
        return nil;
    }
    if ([image respondsToSelector:@selector(resizableImageWithCapInsets:)]) {
        return [image resizableImageWithCapInsets:UIEdgeInsetsZero];
    }
    return [image stretchableImageWithLeftCapWidth:0 topCapHeight:0];
}

void ZCApplyNavigationBarAppearance(UINavigationBar *bar) {
    if (!bar) {
        return;
    }
    BOOL flat = ZCIsFlatStyle();
    BOOL dark = ZCIsDarkModeEnabled();
    bar.translucent = NO;
    bar.barStyle = UIBarStyleBlack;
    if (flat) {
        if ([bar respondsToSelector:@selector(setBarTintColor:)]) {
            bar.barTintColor = dark ? ZCColorFromHex(0x1C1C1E) : ZCPrimaryBlueColor();
        }
        bar.tintColor = dark ? ZCPrimaryBlueColor() : [UIColor whiteColor];
    } else {
        bar.tintColor = nil;
        bar.tintColor = dark ? ZCColorFromHex(0x1C1C1E) : ZCPrimaryBlueColor();
        [bar setNeedsLayout];
        [bar setNeedsDisplay];
    }
}

void ZCApplyTabBarAppearance(UITabBar *tabBar) {
    if (!tabBar) {
        return;
    }
    BOOL flat = ZCIsFlatStyle();
    BOOL dark = ZCIsDarkModeEnabled();
    tabBar.tintColor = ZCPrimaryBlueColor();
    if (flat) {
        if ([tabBar respondsToSelector:@selector(setBarTintColor:)]) {
            tabBar.barTintColor = dark ? ZCColorFromHex(0x1C1C1E) : ZCSurfaceColor();
        }
        if ([tabBar respondsToSelector:@selector(setTranslucent:)]) {
            tabBar.translucent = NO;
        }
    } else {
        if ([tabBar respondsToSelector:@selector(setBackgroundImage:)]) {
            tabBar.backgroundImage = ZCStretchableGradientImage(dark ? 0x262628 : 0x4B4B4E,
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

void ZCShowAlert(NSString *title, NSString *message) {
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:title
                                                    message:message
                                                   delegate:nil
                                          cancelButtonTitle:@"好"
                                          otherButtonTitles:nil];
    [alert show];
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
