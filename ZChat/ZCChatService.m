#import "ZCChatService.h"

NSString * const ZCChatServiceErrorDomain = @"com.zchat.legacy.service";

NSString * const ZCServiceMessagesDidChangeNotification = @"ZCServiceMessagesDidChange";
NSString * const ZCServiceContactsDidChangeNotification = @"ZCServiceContactsDidChange";
NSString * const ZCServiceConnectionDidChangeNotification = @"ZCServiceConnectionDidChange";
NSString * const ZCServiceSessionDidExpireNotification = @"ZCServiceSessionDidExpire";
NSString * const ZCServiceNoticeNotification = @"ZCServiceNotice";
NSString * const ZCServiceMuteStateDidChangeNotification = @"ZCServiceMuteStateDidChange";
NSString * const ZCSpecialCareAlertNotification = @"ZCSpecialCareAlert";
NSString * const ZCSpecialCareExtendPromptNotification = @"ZCSpecialCareExtendPrompt";

NSString * const ZCMessageKey = @"message";
NSString * const ZCPeerIDKey = @"peerID";
NSString * const ZCErrorMessageKey = @"errorMessage";

NSError *ZCMakeError(ZCChatServiceErrorCode code, NSString *message) {
    NSString *desc = message.length > 0 ? message : @"操作失败";
    return [NSError errorWithDomain:ZCChatServiceErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: desc}];
}
