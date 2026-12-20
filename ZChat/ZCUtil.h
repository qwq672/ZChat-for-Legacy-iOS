#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "ZCWeakReference.h"
#import "ZCJSON.h"

NSString *ZCBase64Encode(NSData *data);
NSData *ZCBase64Decode(NSString *string);
NSData *ZCSHA1(NSData *data);
NSData *ZCRandomBytes(NSUInteger length);
NSString *ZCPercentEncode(NSString *string);
NSString *ZCFormEncodeParameters(NSDictionary *parameters);
NSDate *ZCParseServerDate(NSString *string);
NSString *ZCChatTimeString(NSDate *date);
NSString *ZCRelativeTimeString(NSDate *date);
NSString *ZCStableHashHex(NSString *string);
NSString *ZCStringValue(id value);
BOOL ZCIsDigits(NSString *string);
NSString *ZCPreviewTextForMessage(NSString *text, NSString *msgType, BOOL recalled);
NSString *ZCLegacyEmojiDisplayText(NSString *text);
// AppDoge 软件分享：兼容软件消息、JSON 卡片和普通文本中的 /app/<id> 链接。
NSString *ZCAppDogeAppURLString(NSString *text, NSString *msgType);
NSString *ZCAppDogeAppName(NSString *text, NSString *msgType);
BOOL ZCIsValidOnlineUsername(NSString *name);

// Modal presentation helpers with iOS 4 implementations.
void ZCPresentModalController(UIViewController *parent, UIViewController *controller, BOOL animated);
void ZCDismissModalController(UIViewController *controller, BOOL animated, void (^completion)(void));

// Conversation keys: private chats use the raw user ID, groups use "group_<id>".
NSString *ZCGroupChatKey(NSString *groupID);
BOOL ZCIsGroupChatKey(NSString *key);
NSString *ZCChatIDFromKey(NSString *key);
