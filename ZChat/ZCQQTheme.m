#import "ZCQQTheme.h"

static NSString * const kZCQQSkinDefaultsKey = @"zchat.qq.skin";

NSInteger ZCQQCurrentSkin(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSInteger skin = [defaults integerForKey:kZCQQSkinDefaultsKey];
    if (skin < 0 || skin > 3) skin = 0;
    return skin;
}

void ZCSetQQCurrentSkin(NSInteger skin) {
    if (skin < 0 || skin > 3) skin = 0;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults integerForKey:kZCQQSkinDefaultsKey] == skin) return;
    [defaults setInteger:skin forKey:kZCQQSkinDefaultsKey];
    [defaults synchronize];
    void (^notify)(void) = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"ZCThemeDidChange" object:nil];
    };
    if ([NSThread isMainThread]) {
        notify();
    } else {
        dispatch_async(dispatch_get_main_queue(), notify);
    }
}

NSString *ZCQQSkinName(NSInteger skin) {
    switch (skin) {
        case 1: return @"紫色花语 Purple";
        case 2: return @"怀旧纸张 OldPaper";
        case 3: return @"工业时代 Industry";
        case 0:
        default: return @"经典 Classic";
    }
}

UIImage *ZCQQSkinBackgroundImage(void) {
    static UIImage *cached[4] = {nil, nil, nil, nil};
    NSInteger skin = ZCQQCurrentSkin();
    if (!cached[skin]) {
        cached[skin] = [UIImage imageNamed:[NSString stringWithFormat:@"qq_skin_bg_%ld", (long)skin]];
    }
    return cached[skin];
}

void ZCQQApplySkinBackgroundToTableView(UITableView *tableView) {
    if (!tableView) return;
    tableView.backgroundColor = [UIColor clearColor];
    UIImageView *bg = nil;
    if ([tableView.backgroundView isKindOfClass:[UIImageView class]]) {
        bg = (UIImageView *)tableView.backgroundView;
    } else {
        bg = [[UIImageView alloc] initWithFrame:tableView.bounds];
        bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        tableView.backgroundView = bg;
    }
    bg.contentMode = UIViewContentModeScaleToFill;
    bg.image = ZCQQSkinBackgroundImage();
}

UIImage *ZCQQBubbleImage(BOOL outgoing) {
    static UIImage *sendBubble = nil;
    static UIImage *recvBubble = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UIImage *sendRaw = [UIImage imageNamed:@"qq_bubble_send"];
        // qq_bubble_send 取自 QQ 的蓝色渐变气泡（尾巴在右侧），leftCap 24 保住右侧 14pt 尖角区不横向拉伸。
        sendBubble = [sendRaw stretchableImageWithLeftCapWidth:24.0 topCapHeight:11.0];
        UIImage *recvRaw = [UIImage imageNamed:@"qq_bubble_recv"];
        // qq_bubble_recv 尾巴在左侧，leftCap 14 保住左侧尾巴与圆角。
        recvBubble = [recvRaw stretchableImageWithLeftCapWidth:14.0 topCapHeight:12.0];
    });
    return outgoing ? (sendBubble ?: recvBubble) : recvBubble;
}

UIImage *ZCQQImageFrameImage(void) {
    static UIImage *frameImage = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        frameImage = [[UIImage imageNamed:@"qq_image_frame"] stretchableImageWithLeftCapWidth:8.0 topCapHeight:8.0];
    });
    return frameImage;
}

unsigned int ZCQQNavigationBarBaseHex(void) {
    switch (ZCQQCurrentSkin()) {
        case 1: return 0x6A3A7C;
        case 2: return 0xA8732F;
        case 3: return 0x353B42;
        case 0:
        default: return 0x2A7EC4;
    }
}
