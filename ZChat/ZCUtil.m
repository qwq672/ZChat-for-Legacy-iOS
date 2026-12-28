#import "ZCUtil.h"
#import "ZCChatService.h"
#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdlib.h>

static char kZCIPadPopoverControllerKey;

NSString * const ZCKeyboardWillChangeFrameNotificationName = @"UIKeyboardWillChangeFrameNotification";

void ZCPresentModalController(UIViewController *parent, UIViewController *controller, BOOL animated) {
    if (!parent || !controller) return;
    // iPad 上 UIImagePickerController 的相册来源必须以 popover 呈现，直接全屏 modal
    // 会在 iOS 8~10 上抛 NSInvalidArgumentException 导致闪退；拍照在 iOS 8+ 可全屏。
    if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad &&
        [controller isKindOfClass:[UIImagePickerController class]]) {
        UIImagePickerController *picker = (UIImagePickerController *)controller;
        BOOL hasPopoverAPI = [controller respondsToSelector:@selector(popoverPresentationController)];
        BOOL needsPopover = picker.sourceType != UIImagePickerControllerSourceTypeCamera || !hasPopoverAPI;
        if (needsPopover) {
            // popover 锚点必须已挂载到窗口，否则 iOS 8~10 上 present 会抛异常闪退。
            UIView *anchorView = parent.view.window ? parent.view : nil;
            if (!anchorView) {
                UIView *rootView = [UIApplication sharedApplication].keyWindow.rootViewController.view;
                if (rootView.window) anchorView = rootView;
            }
            if (!anchorView) return;
            CGRect rect = CGRectMake(anchorView.bounds.size.width / 2.0,
                                     anchorView.bounds.size.height / 2.0, 1.0, 1.0);
            if (hasPopoverAPI) {
                // iOS 8+：UIPopoverPresentationController 属于 iOS 8 SDK，
                // 用 respondsToSelector + KVC 设置锚点，避免在 iOS 7.1 SDK 硬链接新类符号。
                ((void (*)(id, SEL, NSInteger))objc_msgSend)(controller, @selector(setModalPresentationStyle:), 7);
                id pop = [controller performSelector:@selector(popoverPresentationController)];
                if (pop) {
                    [pop setValue:anchorView forKey:@"sourceView"];
                    [pop setValue:[NSValue valueWithCGRect:rect] forKey:@"sourceRect"];
                    [pop setValue:@(UIPopoverArrowDirectionAny) forKey:@"permittedArrowDirections"];
                    // 锚点写入失败时 present 会抛 NSInvalidArgumentException，宁可安全放弃。
                    id appliedAnchor = [pop valueForKey:@"sourceView"];
                    if (![appliedAnchor isKindOfClass:[UIView class]]) return;
                }
            } else {
                // iOS 4~7 iPad：使用 UIPopoverController 并关联到 content VC，防止提前释放。
                Class popoverClass = NSClassFromString(@"UIPopoverController");
                if (popoverClass) {
                    id popover = ((id (*)(id, SEL))objc_msgSend)(popoverClass, @selector(alloc));
                    popover = ((id (*)(id, SEL, UIViewController *))objc_msgSend)(
                        popover, @selector(initWithContentViewController:), controller);
                    if (popover) {
                        objc_setAssociatedObject(controller, &kZCIPadPopoverControllerKey,
                                                 popover, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        ((void (*)(id, SEL, CGRect, UIView *, NSUInteger, BOOL))objc_msgSend)(
                            popover, @selector(presentPopoverFromRect:inView:permittedArrowDirections:animated:),
                            rect, anchorView, (NSUInteger)UIPopoverArrowDirectionAny, animated);
                        return;
                    }
                }
            }
        }
    }
    if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad) {
        // iPad 上父控制器视图未挂载窗口或已在呈现其它控制器时继续 present，
        // 在 iOS 8~10 会抛异常闪退；此处安全放弃本次呈现。
        if (!parent.view.window) return;
        if ([parent respondsToSelector:@selector(presentedViewController)] &&
            [parent presentedViewController] != nil) return;
    }
    if ([parent respondsToSelector:@selector(presentViewController:animated:completion:)]) {
        [parent presentViewController:controller animated:animated completion:nil];
    } else {
        [parent presentModalViewController:controller animated:animated];
    }
}

void ZCDismissModalController(UIViewController *controller, BOOL animated, void (^completion)(void)) {
    if (!controller) {
        if (completion) completion();
        return;
    }
    id popover = objc_getAssociatedObject(controller, &kZCIPadPopoverControllerKey);
    if (popover && [popover respondsToSelector:@selector(dismissPopoverAnimated:)]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(popover, @selector(dismissPopoverAnimated:), animated);
        objc_setAssociatedObject(controller, &kZCIPadPopoverControllerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (completion) completion();
        return;
    }
    if ([controller respondsToSelector:@selector(dismissViewControllerAnimated:completion:)]) {
        [controller dismissViewControllerAnimated:animated completion:completion];
    } else {
        [controller dismissModalViewControllerAnimated:animated];
        if (completion) completion();
    }
}

void ZCShowActionSheet(UIActionSheet *sheet, UIView *anchorView) {
    if (!sheet || sheet.window) return; // 已显示时重复 showFromRect/showInView 会抛异常
    UIView *view = anchorView;
    if (!view || !view.window) {
        view = [UIApplication sharedApplication].keyWindow.rootViewController.view;
    }
    if (!view) {
        view = [UIApplication sharedApplication].keyWindow;
    }
    if (!view || !view.window) {
        // iPad 上 showInView:nil / showFromRect 无窗口锚点必抛异常；窗口尚未就绪时宁可放弃本次弹窗。
        return;
    }
    if (view.bounds.size.width <= 0.0 || view.bounds.size.height <= 0.0) return;
    if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad) {
        // iPad 的 UIActionSheet 以 popover 呈现，必须提供锚点矩形，否则可能显示错乱或崩溃。
        CGRect rect = CGRectMake(view.bounds.size.width / 2.0,
                                 view.bounds.size.height / 2.0, 1.0, 1.0);
        [sheet showFromRect:rect inView:view animated:YES];
    } else {
        [sheet showInView:view];
    }
}

@interface ZCPhotoAlbumSaver : NSObject
@property (nonatomic, copy) void (^completion)(NSError *error);
@end

static NSMutableSet *ZCPhotoAlbumSavers(void) {
    static NSMutableSet *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSMutableSet set];
    });
    return set;
}

@implementation ZCPhotoAlbumSaver

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo {
    (void)image;
    (void)contextInfo;
    ZCPhotoAlbumSaver *keepAlive = self;
    (void)keepAlive;
    void (^block)(NSError *) = self.completion;
    self.completion = nil;
    if (block) block(error);
    @synchronized ([ZCPhotoAlbumSaver class]) {
        [ZCPhotoAlbumSavers() removeObject:self];
    }
}

@end

void ZCSaveImageToAlbum(UIImage *image, void (^completion)(NSError *error)) {
    if (!image) {
        if (completion) completion([NSError errorWithDomain:@"ZChatPhoto" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"图片不可用"}]);
        return;
    }
    ZCPhotoAlbumSaver *saver = [[ZCPhotoAlbumSaver alloc] init];
    saver.completion = completion;
    @synchronized ([ZCPhotoAlbumSaver class]) {
        [ZCPhotoAlbumSavers() addObject:saver];
    }
    UIImageWriteToSavedPhotosAlbum(image, saver, @selector(image:didFinishSavingWithError:contextInfo:), NULL);
}

NSString *ZCBase64Encode(NSData *data) {
    static const char table[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const unsigned char *bytes = (const unsigned char *)data.bytes;
    NSUInteger len = data.length;
    if (len == 0) {
        return @"";
    }
    NSUInteger outputLen = ((len + 2) / 3) * 4;
    char *output = (char *)malloc(outputLen + 1);
    if (!output) {
        return @"";
    }
    NSUInteger outIndex = 0;
    for (NSUInteger i = 0; i < len; i += 3) {
        NSUInteger remaining = len - i;
        unsigned int value = ((unsigned int)bytes[i]) << 16;
        if (remaining > 1) {
            value |= ((unsigned int)bytes[i + 1]) << 8;
        }
        if (remaining > 2) {
            value |= (unsigned int)bytes[i + 2];
        }
        output[outIndex++] = table[(value >> 18) & 0x3F];
        output[outIndex++] = table[(value >> 12) & 0x3F];
        output[outIndex++] = remaining > 1 ? table[(value >> 6) & 0x3F] : '=';
        output[outIndex++] = remaining > 2 ? table[value & 0x3F] : '=';
    }
    output[outIndex] = '\0';
    NSString *result = [[NSString alloc] initWithBytes:output length:outIndex encoding:NSASCIIStringEncoding];
    free(output);
    return result ?: @"";
}

NSData *ZCBase64Decode(NSString *string) {
    if (string.length == 0) {
        return nil;
    }
    NSData *ascii = [string dataUsingEncoding:NSASCIIStringEncoding];
    if (ascii.length == 0) {
        return nil;
    }
    static int8_t table[256];
    static BOOL tableReady = NO;
    if (!tableReady) {
        for (int i = 0; i < 256; i++) {
            table[i] = -1;
        }
        const char *alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        for (int i = 0; i < 64; i++) {
            table[(unsigned char)alphabet[i]] = (int8_t)i;
        }
        tableReady = YES;
    }
    const unsigned char *bytes = (const unsigned char *)ascii.bytes;
    NSUInteger len = ascii.length;
    NSMutableData *output = [NSMutableData dataWithCapacity:(len * 3) / 4];
    unsigned int accumulator = 0;
    NSInteger bits = 0;
    for (NSUInteger i = 0; i < len; i++) {
        unsigned char c = bytes[i];
        if (c == '=') {
            break;
        }
        int8_t value = table[c];
        if (value < 0) {
            if (c == '\r' || c == '\n' || c == ' ' || c == '\t') {
                continue;
            }
            return nil;
        }
        accumulator = (accumulator << 6) | (unsigned int)value;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            unsigned char byte = (unsigned char)((accumulator >> bits) & 0xFF);
            [output appendBytes:&byte length:1];
        }
    }
    return output;
}

NSData *ZCSHA1(NSData *data) {
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
    return [NSData dataWithBytes:digest length:sizeof(digest)];
}

NSData *ZCRandomBytes(NSUInteger length) {
    unsigned char *buffer = malloc(length);
    if (!buffer) {
        return nil;
    }
    if (SecRandomCopyBytes(kSecRandomDefault, length, buffer) != errSecSuccess) {
        for (NSUInteger i = 0; i < length; i++) {
            buffer[i] = (unsigned char)(arc4random() & 0xFF);
        }
    }
    NSData *result = [NSData dataWithBytes:buffer length:length];
    free(buffer);
    return result;
}

NSString *ZCPercentEncode(NSString *string) {
    if (!string) {
        return @"";
    }
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    const unsigned char *bytes = (const unsigned char *)data.bytes;
    NSUInteger len = data.length;
    if (len == 0) {
        return @"";
    }
    static const char hex[] = "0123456789ABCDEF";
    char *buffer = (char *)malloc(len * 3 + 1);
    if (!buffer) {
        return @"";
    }
    NSUInteger outIndex = 0;
    for (NSUInteger i = 0; i < len; i++) {
        unsigned char c = bytes[i];
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') ||
            c == '-' || c == '_' || c == '.' || c == '~') {
            buffer[outIndex++] = (char)c;
        } else {
            buffer[outIndex++] = '%';
            buffer[outIndex++] = hex[(c >> 4) & 0x0F];
            buffer[outIndex++] = hex[c & 0x0F];
        }
    }
    NSString *out = [[NSString alloc] initWithBytes:buffer length:outIndex encoding:NSASCIIStringEncoding];
    free(buffer);
    return out ?: @"";
}

NSString *ZCFormEncodeParameters(NSDictionary *parameters) {
    if (parameters.count == 0) {
        return @"";
    }
    NSArray *keys = [[parameters allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return [a compare:b];
    }];
    NSMutableArray *pairs = [NSMutableArray arrayWithCapacity:keys.count];
    for (id key in keys) {
        id value = [parameters objectForKey:key];
        if (value == nil) {
            continue;
        }
        NSString *k = ZCPercentEncode(ZCStringValue(key));
        NSString *v = ZCPercentEncode(ZCStringValue(value));
        [pairs addObject:[NSString stringWithFormat:@"%@=%@", k, v]];
    }
    return [pairs componentsJoinedByString:@"&"];
}

NSString *ZCStringValue(id value) {
    if (value == nil || value == [NSNull null]) {
        return @"";
    }
    if ([value isKindOfClass:[NSString class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value stringValue];
    }
    return [value description];
}

BOOL ZCIsDigits(NSString *string) {
    if (string.length == 0) {
        return NO;
    }
    NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    return [string rangeOfCharacterFromSet:nonDigits].location == NSNotFound;
}

static NSDateFormatter *ZCSharedServerFormatter(void) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        [formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
        [formatter setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
        [formatter setTimeZone:[NSTimeZone timeZoneForSecondsFromGMT:8 * 3600]];
    });
    return formatter;
}

NSDate *ZCParseServerDate(NSString *string) {
    if (string.length == 0) {
        return nil;
    }
    return [ZCSharedServerFormatter() dateFromString:string];
}

static BOOL ZCSameDay(NSDate *a, NSDate *b) {
    NSCalendar *calendar = [NSCalendar currentCalendar];
    NSDateComponents *ca = [calendar components:(NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit) fromDate:a];
    NSDateComponents *cb = [calendar components:(NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit) fromDate:b];
    return ca.year == cb.year && ca.month == cb.month && ca.day == cb.day;
}

NSString *ZCChatTimeString(NSDate *date) {
    if (!date) {
        return @"";
    }
    NSDate *now = [NSDate date];
    static NSDateFormatter *hm = nil;
    static NSDateFormatter *mdhm = nil;
    static NSDateFormatter *ymdhm = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSLocale *posix = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        hm = [[NSDateFormatter alloc] init];
        [hm setLocale:posix];
        [hm setDateFormat:@"HH:mm"];
        mdhm = [[NSDateFormatter alloc] init];
        [mdhm setLocale:posix];
        [mdhm setDateFormat:@"MM-dd HH:mm"];
        ymdhm = [[NSDateFormatter alloc] init];
        [ymdhm setLocale:posix];
        [ymdhm setDateFormat:@"yyyy-MM-dd HH:mm"];
    });
    if (ZCSameDay(date, now)) {
        return [hm stringFromDate:date];
    }
    NSDate *yesterday = [now dateByAddingTimeInterval:-86400.0];
    if (ZCSameDay(date, yesterday)) {
        return [NSString stringWithFormat:@"昨天 %@", [hm stringFromDate:date]];
    }
    NSCalendar *calendar = [NSCalendar currentCalendar];
    NSDateComponents *c1 = [calendar components:NSYearCalendarUnit fromDate:date];
    NSDateComponents *c2 = [calendar components:NSYearCalendarUnit fromDate:now];
    if (c1.year == c2.year) {
        return [mdhm stringFromDate:date];
    }
    return [ymdhm stringFromDate:date];
}

NSString *ZCRelativeTimeString(NSDate *date) {
    if (!date) {
        return @"";
    }
    NSDate *now = [NSDate date];
    static NSDateFormatter *hm = nil;
    static NSDateFormatter *md = nil;
    static NSDateFormatter *ymd = nil;
    static NSDateFormatter *weekday = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSLocale *posix = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        hm = [[NSDateFormatter alloc] init];
        [hm setLocale:posix];
        [hm setDateFormat:@"HH:mm"];
        md = [[NSDateFormatter alloc] init];
        [md setLocale:posix];
        [md setDateFormat:@"MM-dd"];
        ymd = [[NSDateFormatter alloc] init];
        [ymd setLocale:posix];
        [ymd setDateFormat:@"yyyy-MM-dd"];
        weekday = [[NSDateFormatter alloc] init];
        [weekday setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"zh_CN"]];
        [weekday setDateFormat:@"EEEE"];
    });
    if (ZCSameDay(date, now)) {
        return [hm stringFromDate:date];
    }
    NSDate *yesterday = [now dateByAddingTimeInterval:-86400.0];
    if (ZCSameDay(date, yesterday)) {
        return @"昨天";
    }
    NSTimeInterval diff = [now timeIntervalSinceDate:date];
    if (diff > 0 && diff < 6 * 86400.0) {
        return [weekday stringFromDate:date];
    }
    NSCalendar *calendar = [NSCalendar currentCalendar];
    NSDateComponents *c1 = [calendar components:NSYearCalendarUnit fromDate:date];
    NSDateComponents *c2 = [calendar components:NSYearCalendarUnit fromDate:now];
    if (c1.year == c2.year) {
        return [md stringFromDate:date];
    }
    return [ymd stringFromDate:date];
}

NSString *ZCStableHashHex(NSString *string) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    const unsigned char *bytes = (const unsigned char *)data.bytes;
    NSUInteger len = data.length;
    uint64_t hash = 1469598103934665603ULL;
    for (NSUInteger i = 0; i < len; i++) {
        hash ^= (uint64_t)bytes[i];
        hash *= 1099511628211ULL;
    }
    return [NSString stringWithFormat:@"%016llx", (unsigned long long)hash];
}

NSString *ZCLegacyEmojiDisplayText(NSString *text) {
    NSString *value = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (value.length == 0) {
        return @"😊";
    }
    static NSDictionary *legacyMap = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        legacyMap = @{
            @"[emoji]": @"😊", @"[表情]": @"😊",
            @"[微笑]": @"😊", @"[smile]": @"😊", @":smile:": @"😊",
            @"[笑]": @"😄", @"[大笑]": @"😄", @":smiley:": @"😄",
            @"[哭]": @"😭", @"[大哭]": @"😭", @":cry:": @"😭",
            @"[流泪]": @"😢", @"[委屈]": @"🥺",
            @"[爱心]": @"❤️", @"[心]": @"❤️", @":heart:": @"❤️",
            @"[赞]": @"👍", @"[点赞]": @"👍", @":thumbsup:": @"👍",
            @"[握手]": @"🤝", @"[拥抱]": @"🤗",
            @"[生气]": @"😠", @":angry:": @"😠",
            @"[惊讶]": @"😮", @"[疑问]": @"🤔",
            @"[睡觉]": @"😴", @"[酷]": @"😎",
            @"[捂脸]": @"🤦", @"[笑哭]": @"😂", @":joy:": @"😂"
        };
    });
    return legacyMap[value] ?: value;
}

static NSDictionary *ZCAppDogeJSONDictionary(NSString *text) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![trimmed hasPrefix:@"{"] || ![trimmed hasSuffix:@"}"]) {
        return nil;
    }
    NSData *data = [trimmed dataUsingEncoding:NSUTF8StringEncoding];
    id object = ZCJSONParseData(data);
    return [object isKindOfClass:[NSDictionary class]] ? object : nil;
}

NSString *ZCAppDogeAppURLString(NSString *text, NSString *msgType) {
    NSString *value = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (value.length == 0) {
        return nil;
    }
    NSDictionary *json = ZCAppDogeJSONDictionary(value);
    if (json) {
        NSString *candidate = ZCStringValue(json[@"url"] ?: json[@"link"] ?: json[@"app_url"]);
        if (candidate.length > 0) {
            value = candidate;
        } else {
            value = ZCStringValue(json[@"id"] ?: json[@"app_id"]);
        }
    }
    static NSSet *explicitTypes = nil;
    static NSRegularExpression *appLinkRegex = nil;
    static dispatch_once_t appParseOnce;
    dispatch_once(&appParseOnce, ^{
        explicitTypes = [NSSet setWithObjects:@"app", @"software", @"appdoge", @"appdoge_app", @"app_share", @"software_card", nil];
        appLinkRegex = [NSRegularExpression regularExpressionWithPattern:@"(?:https?://)?(?:www\\.)?appdoge\\.cn/app/[0-9]+" options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    BOOL explicitCard = [explicitTypes containsObject:[msgType lowercaseString]] || json != nil;
    // 只有明确的软件消息/JSON 卡片才允许用纯数字作为软件 ID；普通数字永远是聊天文本。
    if (ZCIsDigits(value)) {
        return explicitCard ? [NSString stringWithFormat:@"https://appdoge.cn/app/%@", value] : nil;
    }
    NSTextCheckingResult *match = [appLinkRegex firstMatchInString:value options:0 range:NSMakeRange(0, value.length)];
    if (!match) {
        return nil;
    }
    // 普通聊天必须整条消息都是链接才转成卡片，避免讨论链接的消息被误替换。
    if (!explicitCard && (match.range.location != 0 || match.range.length != value.length)) {
        return nil;
    }
    NSString *result = [value substringWithRange:match.range];
    if (![result hasPrefix:@"http"]) {
        result = [@"https://" stringByAppendingString:result];
    }
    return result;
}

NSString *ZCAppDogeAppName(NSString *text, NSString *msgType) {
    NSDictionary *json = ZCAppDogeJSONDictionary(text);
    NSString *name = ZCStringValue(json[@"name"] ?: json[@"title"] ?: json[@"app_name"]);
    return name.length > 0 ? name : @"AppDoge 软件";
}


NSDictionary *ZCJuboCardDictionary(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || [text rangeOfString:@"__zchat_jubo_card"].location == NSNotFound) {
        return nil;
    }
    id object = ZCJSONParseData([text dataUsingEncoding:NSUTF8StringEncoding]);
    if (![object isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSDictionary *dict = (NSDictionary *)object;
    if ([dict[@"__zchat_jubo_card"] integerValue] != 1) {
        return nil;
    }
    NSInteger postID = [dict[@"id"] integerValue];
    if (postID <= 0) {
        return nil;
    }
    NSString *name = ZCStringValue(dict[@"name"]);
    NSString *avatar = ZCStringValue(dict[@"avatar"]);
    NSString *preview = ZCJuboExcerpt(ZCStringValue(dict[@"preview"]), 80);
    return @{
        @"id": @(postID),
        @"name": [name substringToIndex:MIN((NSUInteger)40, name.length)],
        @"avatar": [avatar substringToIndex:MIN((NSUInteger)200, avatar.length)],
        @"preview": preview,
        @"created_at": @([dict[@"created_at"] integerValue])
    };
}

NSDictionary *ZCChatDeleteCardDictionary(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || [text rangeOfString:@"__zchat_del_chat_card"].location == NSNotFound) {
        return nil;
    }
    id object = ZCJSONParseData([text dataUsingEncoding:NSUTF8StringEncoding]);
    if (![object isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *dict = (NSDictionary *)object;
    if ([dict[@"__zchat_del_chat_card"] integerValue] != 1) return nil;
    NSString *state = ZCStringValue(dict[@"state"]);
    if (![state isEqualToString:@"done"] && ![state isEqualToString:@"refused"] &&
        ![state isEqualToString:@"canceled"] && ![state isEqualToString:@"pending"]) {
        state = @"pending";
    }
    return @{
        @"state": state,
        @"from": ZCStringValue(dict[@"from"]),
        @"to": ZCStringValue(dict[@"to"]),
        @"req_at": ZCStringValue(dict[@"req_at"])
    };
}

NSString *ZCFindForbiddenWord(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return nil;
    NSString *lower = [text lowercaseString];
    for (NSString *word in @[@"chat.xhmc.ink", @"xhmc", @"星辉chat", @"星辉"]) {
        if ([lower rangeOfString:[word lowercaseString]].location != NSNotFound) return word;
    }
    return nil;
}

NSDictionary *ZCMiniAppCardDictionary(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || [text rangeOfString:@"__zchat_miniapp_card"].location == NSNotFound) {
        return nil;
    }
    id object = ZCJSONParseData([text dataUsingEncoding:NSUTF8StringEncoding]);
    if (![object isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *dict = (NSDictionary *)object;
    if ([dict[@"__zchat_miniapp_card"] integerValue] != 1) return nil;
    NSString *rid = ZCStringValue(dict[@"rid"]);
    if (rid.length != 16) return nil;
    NSString *name = ZCStringValue(dict[@"name"]);
    if (name.length > 40) name = [name substringToIndex:40];
    NSString *intro = ZCStringValue(dict[@"intro"]);
    if (intro.length > 120) intro = [intro substringToIndex:120];
    NSString *kind = [ZCStringValue(dict[@"kind"]) isEqualToString:@"game"] ? @"game" : @"app";
    NSString *logo = ZCStringValue(dict[@"logo"]);
    if (![logo hasPrefix:@"storage/mini-program/"]) logo = @"";
    NSInteger views = MAX(0, [dict[@"views"] integerValue]);
    return @{@"rid": rid, @"name": name, @"intro": intro, @"kind": kind, @"logo": logo, @"views": @(views)};
}

NSDictionary *ZCGroupInviteCardDictionary(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || [text rangeOfString:@"__zchat_group_invite"].location == NSNotFound) {
        return nil;
    }
    id object = ZCJSONParseData([text dataUsingEncoding:NSUTF8StringEncoding]);
    if (![object isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *dict = (NSDictionary *)object;
    if ([dict[@"__zchat_group_invite"] integerValue] != 1) return nil;
    NSInteger gid = [dict[@"gid"] integerValue];
    if (gid <= 0) return nil;
    NSString *name = ZCStringValue(dict[@"name"]);
    if (name.length > 30) name = [name substringToIndex:30];
    NSString *avatar = ZCStringValue(dict[@"avatar"]);
    if (avatar.length > 200) avatar = [avatar substringToIndex:200];
    NSString *fromName = ZCStringValue(dict[@"from_name"]);
    if (fromName.length > 20) fromName = [fromName substringToIndex:20];
    return @{
        @"gid": @(gid),
        @"name": name,
        @"avatar": avatar,
        @"members": @([dict[@"members"] integerValue]),
        @"from": @([dict[@"from"] integerValue]),
        @"from_name": fromName
    };
}

static NSString *ZCSpecialCareDefaultsKey(NSString *accountID) {
    return [NSString stringWithFormat:@"zchat.specialCare.%@", accountID.length > 0 ? accountID : @"default"];
}

BOOL ZCIsSpecialCareUserForAccount(NSString *userID, NSString *accountID) {
    if (userID.length == 0) return NO;
    NSArray *arr = [[NSUserDefaults standardUserDefaults] arrayForKey:ZCSpecialCareDefaultsKey(accountID)];
    return [arr isKindOfClass:[NSArray class]] && [arr containsObject:userID];
}

void ZCSetSpecialCareUserForAccount(NSString *userID, NSString *accountID, BOOL enabled) {
    if (userID.length == 0) return;
    NSString *key = ZCSpecialCareDefaultsKey(accountID);
    NSArray *arr = [[NSUserDefaults standardUserDefaults] arrayForKey:key];
    NSMutableArray *list = [arr isKindOfClass:[NSArray class]] ? [arr mutableCopy] : [NSMutableArray array];
    [list removeObject:userID];
    if (enabled) [list addObject:userID];
    [[NSUserDefaults standardUserDefaults] setObject:[list copy] forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

NSString *ZCMiniAppCardJSONForApp(NSDictionary *app) {
    if (![app isKindOfClass:[NSDictionary class]]) return nil;
    NSString *rid = ZCStringValue(app[@"rid"]);
    if (rid.length != 16) return nil;
    NSString *name = ZCStringValue(app[@"name"]);
    if (name.length > 40) name = [name substringToIndex:40];
    NSString *intro = ZCStringValue(app[@"intro"]);
    if (intro.length > 120) intro = [intro substringToIndex:120];
    NSString *kind = [ZCStringValue(app[@"kind"]) isEqualToString:@"game"] ? @"game" : @"app";
    NSString *logo = ZCStringValue(app[@"logo"]);
    if (![logo hasPrefix:@"storage/mini-program/"] || ![logo hasSuffix:@".jpg"]) logo = @"";
    NSInteger views = MAX(0, [app[@"views"] integerValue]);
    NSDictionary *card = @{@"__zchat_miniapp_card": @1, @"rid": rid, @"name": name,
                           @"intro": intro, @"kind": kind, @"views": @(views), @"logo": logo};
    NSData *data = ZCJSONSerializeObject(card);
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

NSString *ZCJuboExcerpt(NSString *text, NSUInteger limit) {
    if (![text isKindOfClass:[NSString class]]) return @"";
    NSArray *parts = [text componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *joined = [[parts componentsJoinedByString:@" "] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (joined.length <= limit || limit == 0) return joined;
    return [joined substringToIndex:limit];
}

static BOOL ZCIsVoiceStoragePath(NSString *string) {
    return [string hasPrefix:@"storage/voice/"] || [string hasPrefix:@"/storage/voice/"];
}

NSDictionary *ZCParseVoiceContent(NSString *content) {
    NSString *trimmed = [content stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        return nil;
    }
    if ([trimmed hasPrefix:@"{"]) {
        id object = ZCJSONParseData([trimmed dataUsingEncoding:NSUTF8StringEncoding]);
        if ([object isKindOfClass:[NSDictionary class]]) {
            NSString *url = ZCStringValue(object[@"url"]);
            if (url.length > 0) {
                NSInteger duration = [object[@"duration"] integerValue];
                if (duration < 1) duration = 1;
                if (duration > 15) duration = 15;
                return @{@"url": url, @"duration": @(duration)};
            }
        }
        return nil;
    }
    if (ZCIsVoiceStoragePath(trimmed)) {
        return @{@"url": trimmed, @"duration": @(1)};
    }
    return nil;
}

BOOL ZCIsVoiceMessage(NSString *msgType, NSString *text) {
    if ([msgType isEqualToString:@"voice"]) {
        return YES;
    }
    if (msgType.length > 0 && ![msgType isEqualToString:@"text"]) {
        return NO;
    }
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (ZCIsVoiceStoragePath(trimmed)) {
        return YES;
    }
    if ([trimmed hasPrefix:@"{"]) {
        NSDictionary *info = ZCParseVoiceContent(trimmed);
        NSString *url = info[@"url"];
        if (ZCIsVoiceStoragePath(url)) {
            return YES;
        }
    }
    return NO;
}

NSString *ZCPreviewTextForMessage(NSString *text, NSString *msgType, BOOL recalled) {
    if (recalled) {
        return @"消息已撤回";
    }
    if ([msgType isEqualToString:@"image"]) {
        return @"[图片]";
    }
    if ([msgType isEqualToString:@"voice"]) {
        return @"[语音]";
    }
    if (ZCIsVoiceMessage(msgType, text)) {
        return @"[语音]";
    }
    if ([msgType isEqualToString:@"emoji"]) {
        return ZCLegacyEmojiDisplayText(text);
    }
    NSDictionary *delCard = ZCChatDeleteCardDictionary(text);
    if (delCard) {
        NSString *state = delCard[@"state"];
        if ([state isEqualToString:@"done"]) return @"[聊天记录已删除]";
        if ([state isEqualToString:@"refused"]) return @"[删除聊天记录] 对方已拒绝";
        return @"[删除聊天记录]";
    }
    NSDictionary *inviteCard = ZCGroupInviteCardDictionary(text);
    if (inviteCard) {
        return [NSString stringWithFormat:@"[群邀请] %@", inviteCard[@"name"]];
    }
    NSDictionary *miniCard = ZCMiniAppCardDictionary(text);
    if (miniCard) {
        return [NSString stringWithFormat:@"[小程序] %@", miniCard[@"name"]];
    }
    NSDictionary *juboCard = ZCJuboCardDictionary(text);
    if (juboCard) {
        NSString *excerpt = ZCJuboExcerpt(juboCard[@"preview"], 20);
        return excerpt.length > 0 ? [NSString stringWithFormat:@"[巨博] %@", excerpt] : @"[巨博]";
    }
    if (ZCAppDogeAppURLString(text, msgType)) {
        NSString *name = ZCAppDogeAppName(text, msgType);
        return [NSString stringWithFormat:@"[软件] %@", name];
    }
    if (msgType.length > 0 && ![msgType isEqualToString:@"text"] && ![msgType isEqualToString:@"system"]) {
        return [NSString stringWithFormat:@"[%@]", msgType];
    }
    NSString *singleLine = [[text ?: @"" stringByReplacingOccurrencesOfString:@"\n" withString:@" "] stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    if (singleLine.length > 40) {
        singleLine = [[singleLine substringToIndex:40] stringByAppendingString:@"…"];
    }
    return singleLine;
}

BOOL ZCIsValidOnlineUsername(NSString *name) {
    if (name.length < 3 || name.length > 15) {
        return NO;
    }
    for (NSUInteger i = 0; i < name.length; i++) {
        unichar c = [name characterAtIndex:i];
        BOOL allowed = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                       (c >= '0' && c <= '9') || c == '_' ||
                       (c >= 0x4E00 && c <= 0x9FFF);
        if (!allowed) {
            return NO;
        }
    }
    return YES;
}

NSString *ZCGroupChatKey(NSString *groupID) {
    if (groupID.length == 0) {
        return @"";
    }
    return [NSString stringWithFormat:@"group_%@", groupID];
}

BOOL ZCIsGroupChatKey(NSString *key) {
    return [key isKindOfClass:[NSString class]] && [key hasPrefix:@"group_"];
}

NSString *ZCChatIDFromKey(NSString *key) {
    if (![key isKindOfClass:[NSString class]]) {
        return @"";
    }
    if ([key hasPrefix:@"group_"]) {
        return [key substringFromIndex:6];
    }
    return key;
}

NSString *ZCLoginErrorMessageForError(NSError *error) {
    if (!error) {
        return @"登录失败，请稍后重试";
    }
    NSString *detail = error.localizedDescription ?: @"";
    if ([error.domain isEqualToString:ZCChatServiceErrorDomain]) {
        switch (error.code) {
            case ZCChatServiceErrorAuth: {
                // 认证错误优先透传服务器明确原因（如「账号或密码不正确」）。
                if (detail.length > 0 &&
                    ([detail rangeOfString:@"密码"].location != NSNotFound ||
                     [detail rangeOfString:@"账号"].location != NSNotFound ||
                     [detail rangeOfString:@"未登录"].location != NSNotFound ||
                     [detail rangeOfString:@"过期"].location != NSNotFound ||
                     [detail rangeOfString:@"频繁"].location != NSNotFound ||
                     [detail rangeOfString:@"封禁"].location != NSNotFound ||
                     [detail rangeOfString:@"次数"].location != NSNotFound)) {
                    return detail;
                }
                return @"账号或密码不正确，或登录状态已失效，请重新输入";
            }
            case ZCChatServiceErrorNetwork:
                if ([detail rangeOfString:@"超时"].location != NSNotFound) {
                    return @"网络不佳，连接服务器超时，请检查网络后重试";
                }
                return @"网络不佳或无法连接服务器，请检查网络后重试";
            case ZCChatServiceErrorCert:
                return @"服务器安全证书校验失败，请检查网络或设备时间后重试";
            case ZCChatServiceErrorServer:
                return detail.length > 0 ? [NSString stringWithFormat:@"服务器暂时不可用：%@，请稍后重试", detail]
                                         : @"服务器暂时不可用，请稍后重试";
            case ZCChatServiceErrorProtocol:
                return @"服务器返回数据异常，请稍后重试";
            case ZCChatServiceErrorInvalidInput:
                return detail.length > 0 ? detail : @"请输入账号和密码";
            default:
                break;
        }
    }
    if ([error.domain isEqualToString:NSURLErrorDomain]) {
        switch (error.code) {
            case NSURLErrorNotConnectedToInternet:
                return @"网络不佳（无网络连接），请检查网络后重试";
            case NSURLErrorTimedOut:
                return @"网络不佳，连接服务器超时，请检查网络后重试";
            case NSURLErrorCannotFindHost:
            case NSURLErrorCannotConnectToHost:
            case NSURLErrorDNSLookupFailed:
            case NSURLErrorNetworkConnectionLost:
                return @"服务器未连接或网络不佳，请检查网络后重试";
            case NSURLErrorServerCertificateUntrusted:
            case NSURLErrorServerCertificateHasBadDate:
            case NSURLErrorServerCertificateNotYetValid:
            case NSURLErrorServerCertificateHasUnknownRoot:
            case NSURLErrorSecureConnectionFailed:
                return @"服务器安全证书校验失败，请检查网络或设备时间后重试";
            default:
                break;
        }
    }
    return detail.length > 0 ? detail : @"登录失败，请稍后重试";
}
