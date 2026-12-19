#import "ZCUI.h"
#import "ZCUtil.h"

UIColor *ZCColorFromHex(unsigned int hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:1.0];
}

UIColor *ZCPrimaryBlueColor(void) {
    return ZCColorFromHex(0x2E7CF6);
}

UIColor *ZCLightBackgroundColor(void) {
    return ZCColorFromHex(0xEFEFF4);
}

UIColor *ZCTextColor(void) {
    return ZCColorFromHex(0x1C1C1E);
}

UIColor *ZCMutedTextColor(void) {
    return ZCColorFromHex(0x8E8E93);
}

UIColor *ZCOnlineGreenColor(void) {
    return ZCColorFromHex(0x35C759);
}

UIColor *ZCWarningRedColor(void) {
    return ZCColorFromHex(0xFF3B30);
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
