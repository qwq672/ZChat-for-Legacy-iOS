#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NSString *ZCBase64Encode(NSData *data);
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
