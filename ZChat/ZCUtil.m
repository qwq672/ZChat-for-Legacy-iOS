#import "ZCUtil.h"
#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>
#import <stdlib.h>

NSString *ZCBase64Encode(NSData *data) {
    static const char table[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const unsigned char *bytes = (const unsigned char *)data.bytes;
    NSUInteger len = data.length;
    if (len == 0) {
        return @"";
    }
    NSMutableString *out = [NSMutableString stringWithCapacity:((len + 2) / 3) * 4];
    for (NSUInteger i = 0; i < len; i += 3) {
        NSUInteger remaining = len - i;
        unsigned int value = ((unsigned int)bytes[i]) << 16;
        if (remaining > 1) {
            value |= ((unsigned int)bytes[i + 1]) << 8;
        }
        if (remaining > 2) {
            value |= (unsigned int)bytes[i + 2];
        }
        [out appendFormat:@"%c", table[(value >> 18) & 0x3F]];
        [out appendFormat:@"%c", table[(value >> 12) & 0x3F]];
        if (remaining > 1) {
            [out appendFormat:@"%c", table[(value >> 6) & 0x3F]];
        } else {
            [out appendString:@"="];
        }
        if (remaining > 2) {
            [out appendFormat:@"%c", table[value & 0x3F]];
        } else {
            [out appendString:@"="];
        }
    }
    return out;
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
    NSMutableString *out = [NSMutableString stringWithCapacity:data.length * 3];
    for (NSUInteger i = 0; i < data.length; i++) {
        unsigned char c = bytes[i];
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') ||
            c == '-' || c == '_' || c == '.' || c == '~') {
            [out appendFormat:@"%c", c];
        } else {
            [out appendFormat:@"%%%02X", c];
        }
    }
    return out;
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
    if (msgType.length > 0 && ![msgType isEqualToString:@"text"] && ![msgType isEqualToString:@"system"]) {
        return [NSString stringWithFormat:@"[%@]", msgType];
    }
    NSString *singleLine = [[text ?: @"" stringByReplacingOccurrencesOfString:@"\n" withString:@" "] stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    if (singleLine.length > 40) {
        singleLine = [[singleLine substringToIndex:40] stringByAppendingString:@"…"];
    }
    return singleLine;
}
