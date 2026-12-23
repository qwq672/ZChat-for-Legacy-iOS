#import "ZCMessage.h"
#import "ZCUtil.h"

@implementation ZCMessage

+ (instancetype)messageWithDictionary:(NSDictionary *)dictionary {
    ZCMessage *message = [[ZCMessage alloc] init];
    if (![dictionary isKindOfClass:[NSDictionary class]]) {
        return message;
    }
    message.messageID = ZCStringValue(dictionary[@"messageID"]);
    message.clientSeq = [dictionary[@"clientSeq"] integerValue];
    message.fromID = ZCStringValue(dictionary[@"fromID"]);
    message.toID = ZCStringValue(dictionary[@"toID"]);
    message.senderName = ZCStringValue(dictionary[@"senderName"]);
    message.senderAvatar = ZCStringValue(dictionary[@"senderAvatar"]);
    message.text = ZCStringValue(dictionary[@"text"]);
    message.msgType = ZCStringValue(dictionary[@"msgType"]);
    if (message.msgType.length == 0) {
        message.msgType = @"text";
    }
    NSNumber *timestamp = dictionary[@"createdAt"];
    if ([timestamp isKindOfClass:[NSNumber class]] && [timestamp doubleValue] > 0) {
        message.createdAt = [NSDate dateWithTimeIntervalSince1970:[timestamp doubleValue]];
    } else {
        message.createdAt = [NSDate date];
    }
    message.recalled = [dictionary[@"recalled"] boolValue];
    message.pending = [dictionary[@"pending"] boolValue];
    message.failed = [dictionary[@"failed"] boolValue];
    return message;
}

- (NSDictionary *)dictionaryValue {
    return @{
        @"messageID": self.messageID ?: @"",
        @"clientSeq": @(self.clientSeq),
        @"fromID": self.fromID ?: @"",
        @"toID": self.toID ?: @"",
        @"senderName": self.senderName ?: @"",
        @"senderAvatar": self.senderAvatar ?: @"",
        @"text": self.text ?: @"",
        @"msgType": self.msgType ?: @"text",
        @"createdAt": @(self.createdAt ? [self.createdAt timeIntervalSince1970] : 0),
        @"recalled": @(self.recalled),
        @"pending": @(self.pending),
        @"failed": @(self.failed)
    };
}

- (BOOL)isOutgoingForUser:(NSString *)userID {
    return userID.length > 0 && [self.fromID isEqualToString:userID];
}

- (NSString *)displayText {
    if (self.recalled) {
        return @"消息已撤回";
    }
    if ([self.msgType isEqualToString:@"image"]) {
        return @"[图片]";
    }
    if ([self.msgType isEqualToString:@"voice"]) {
        return @"[语音]";
    }
    if ([self.msgType isEqualToString:@"emoji"]) {
        return ZCLegacyEmojiDisplayText(self.text);
    }
    NSDictionary *juboCard = ZCJuboCardDictionary(self.text);
    if (juboCard) return [self previewText];
    NSDictionary *miniCard = ZCMiniAppCardDictionary(self.text);
    if (miniCard) return [self previewText];
    if (ZCGroupInviteCardDictionary(self.text)) return [self previewText];
    if (ZCAppDogeAppURLString(self.text, self.msgType)) {
        return ZCAppDogeAppName(self.text, self.msgType);
    }
    if (self.msgType.length > 0 && ![self.msgType isEqualToString:@"text"] && ![self.msgType isEqualToString:@"system"]) {
        return [NSString stringWithFormat:@"[%@]", self.msgType];
    }
    return self.text ?: @"";
}

- (NSString *)previewText {
    return ZCPreviewTextForMessage(self.text, self.msgType, self.recalled);
}

@end
