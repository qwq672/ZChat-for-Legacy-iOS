#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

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
BOOL ZCIsValidOnlineUsername(NSString *name);

// Conversation keys: private chats use the raw user ID, groups use "group_<id>".
NSString *ZCGroupChatKey(NSString *groupID);
BOOL ZCIsGroupChatKey(NSString *key);
NSString *ZCChatIDFromKey(NSString *key);
