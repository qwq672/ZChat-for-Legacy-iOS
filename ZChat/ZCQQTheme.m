#import "ZCQQTheme.h"

static NSString * const kZCQQSkinDefaultsKey = @"zchat.qq.skin";

static NSInteger ZCQQSanitizedSkin(NSInteger skin) {
    return (skin < 0 || skin > 4) ? 0 : skin;
}

NSInteger ZCQQCurrentSkin(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    return ZCQQSanitizedSkin([defaults integerForKey:kZCQQSkinDefaultsKey]);
}

void ZCSetQQCurrentSkin(NSInteger skin) {
    skin = ZCQQSanitizedSkin(skin);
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
    switch (ZCQQSanitizedSkin(skin)) {
        case 1: return @"紫色花语 Purple";
        case 2: return @"怀旧纸张 OldPaper";
        case 3: return @"工业时代 Industry";
        case 4: return @"静谧深夜 Night";
        case 0:
        default: return @"经典 Classic";
    }
}

BOOL ZCQQIsNightSkin(void) {
    return ZCQQCurrentSkin() == 4;
}

UIImage *ZCQQSkinBackgroundImageForIndex(NSInteger index) {
    static NSMutableDictionary *cache = nil;
    if (!cache) cache = [[NSMutableDictionary alloc] init];
    NSInteger skin = ZCQQSanitizedSkin(index);
    NSString *key = [NSString stringWithFormat:@"%ld", (long)skin];
    UIImage *img = cache[key];
    if (!img) {
        img = [UIImage imageNamed:[NSString stringWithFormat:@"qq_skin_bg_%ld", (long)skin]];
        if (img) cache[key] = img;
    }
    return img;
}

UIImage *ZCQQSkinBackgroundImage(void) {
    return ZCQQSkinBackgroundImageForIndex(ZCQQCurrentSkin());
}

UIImage *ZCQQSkinThumbImage(NSInteger index) {
    return [UIImage imageNamed:[NSString stringWithFormat:@"qq_skin_thumb_%ld", (long)ZCQQSanitizedSkin(index)]];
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
    static UIImage *nightSendBubble = nil;
    static UIImage *nightRecvBubble = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // qq_bubble_send 取自 QQ 的蓝色渐变气泡（尾巴在右侧），leftCap 24 保住右侧尖角区不横向拉伸。
        sendBubble = [[UIImage imageNamed:@"qq_bubble_send"] stretchableImageWithLeftCapWidth:24.0 topCapHeight:11.0];
        // qq_bubble_recv 尾巴在左侧，leftCap 14 保住左侧尾巴与圆角。
        recvBubble = [[UIImage imageNamed:@"qq_bubble_recv"] stretchableImageWithLeftCapWidth:14.0 topCapHeight:12.0];
        // QQ 1.0「静谧深夜」气泡：尾巴在底部左/右下角，topCap 24 保住底部 12pt 尾巴区不纵向拉伸。
        nightRecvBubble = [[UIImage imageNamed:@"qq_bubble_recv_night"] stretchableImageWithLeftCapWidth:12.0 topCapHeight:24.0];
        nightSendBubble = [[UIImage imageNamed:@"qq_bubble_send_night"] stretchableImageWithLeftCapWidth:24.0 topCapHeight:24.0];
    });
    if (ZCQQIsNightSkin()) {
        return outgoing ? (nightSendBubble ?: nightRecvBubble) : nightRecvBubble;
    }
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
        case 4: return 0x37353E;
        case 0:
        default: return 0x2A7EC4;
    }
}

static UIImage *ZCQQCellBackgroundImage(void) {
    static UIImage *cellBg = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cellBg = [[UIImage imageNamed:@"qq_cell_bg"] stretchableImageWithLeftCapWidth:10.0 topCapHeight:12.0];
    });
    return cellBg;
}

void ZCQQApplyCellAppearance(UITableViewCell *cell) {
    if (!cell) return;
    if (ZCQQIsNightSkin()) {
        cell.backgroundView = nil;
        cell.backgroundColor = [UIColor colorWithRed:0.22 green:0.22 blue:0.24 alpha:0.92];
        cell.contentView.backgroundColor = [UIColor clearColor];
    } else {
        UIImageView *bgView = [[UIImageView alloc] initWithImage:ZCQQCellBackgroundImage()];
        bgView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        cell.backgroundView = bgView;
        cell.backgroundColor = [UIColor clearColor];
        cell.contentView.backgroundColor = [UIColor clearColor];
    }
}

static UIImage *ZCQQBuddyTeamImage(void) {
    NSInteger skin = ZCQQCurrentSkin();
    NSString *name = [NSString stringWithFormat:@"qq_buddyteam_%ld", (long)skin];
    UIImage *raw = [UIImage imageNamed:name];
    if (!raw) raw = [UIImage imageNamed:@"qq_buddyteam_0"];
    return [raw stretchableImageWithLeftCapWidth:8.0 topCapHeight:16.0];
}

void ZCQQApplyBuddyTeamHeaderToView(UIView *headerView, UILabel *label) {
    if (!headerView) return;
    NSInteger tag = 88231;
    UIImageView *bg = (UIImageView *)[headerView viewWithTag:tag];
    if (![bg isKindOfClass:[UIImageView class]]) {
        bg = [[UIImageView alloc] initWithFrame:headerView.bounds];
        bg.tag = tag;
        bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        bg.contentMode = UIViewContentModeScaleToFill;
        [headerView insertSubview:bg atIndex:0];
    }
    bg.frame = headerView.bounds;
    bg.image = ZCQQBuddyTeamImage();
    if (label) {
        label.textColor = [UIColor whiteColor];
        label.font = [UIFont boldSystemFontOfSize:12.0];
        label.shadowColor = [UIColor colorWithWhite:0.0 alpha:0.35];
        label.shadowOffset = CGSizeMake(0.0, 1.0);
    }
}

UIImage *ZCQQAIOInputBackgroundImage(void) {
    if (ZCQQIsNightSkin()) {
        return [[UIImage imageNamed:@"qq_aio_input_night"] stretchableImageWithLeftCapWidth:12.0 topCapHeight:11.0];
    }
    return [[UIImage imageNamed:@"qq_aio_input"] stretchableImageWithLeftCapWidth:14.0 topCapHeight:13.0];
}

UIImage *ZCQQBlueButtonBackgroundImage(void) {
    return [[UIImage imageNamed:@"qq_btn_blue"] stretchableImageWithLeftCapWidth:12.0 topCapHeight:18.0];
}
