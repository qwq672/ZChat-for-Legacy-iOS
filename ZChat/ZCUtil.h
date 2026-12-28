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
// 官方 2.3.0 巨博分享卡片：__zchat_jubo_card == 1 的 text 消息。
NSDictionary *ZCJuboCardDictionary(NSString *text);
NSDictionary *ZCMiniAppCardDictionary(NSString *text);
NSDictionary *ZCGroupInviteCardDictionary(NSString *text);
NSDictionary *ZCChatDeleteCardDictionary(NSString *text);
// 与官方网页端一致的违禁词预检：命中返回违禁词，否则返回 nil。
NSString *ZCFindForbiddenWord(NSString *text);
BOOL ZCIsSpecialCareUserForAccount(NSString *userID, NSString *accountID);
void ZCSetSpecialCareUserForAccount(NSString *userID, NSString *accountID, BOOL enabled);
NSString *ZCMiniAppCardJSONForApp(NSDictionary *app);
NSString *ZCJuboExcerpt(NSString *text, NSUInteger limit);
NSString *ZCPreviewTextForMessage(NSString *text, NSString *msgType, BOOL recalled);
NSString *ZCLegacyEmojiDisplayText(NSString *text);
// AppDoge 软件分享：兼容软件消息、JSON 卡片和普通文本中的 /app/<id> 链接。
NSString *ZCAppDogeAppURLString(NSString *text, NSString *msgType);
NSString *ZCAppDogeAppName(NSString *text, NSString *msgType);

// 语音消息：content 为 {"url":...,"duration":N} JSON 字符串或 storage/voice/... 路径。
// 返回 @{@"url": NSString, @"duration": NSNumber(1~15)}；无法解析时返回 nil。
NSDictionary *ZCParseVoiceContent(NSString *content);
// 判断消息是否为语音（msg_type=voice，或文本内容为 storage/voice/... 路径）。
BOOL ZCIsVoiceMessage(NSString *msgType, NSString *text);

BOOL ZCIsValidOnlineUsername(NSString *name);

// 把登录/自动登录的网络或认证错误转换成明确的中文说明，用于弹窗提示。
NSString *ZCLoginErrorMessageForError(NSError *error);

// Modal presentation helpers with iOS 4 implementations.
void ZCPresentModalController(UIViewController *parent, UIViewController *controller, BOOL animated);
void ZCDismissModalController(UIViewController *controller, BOOL animated, void (^completion)(void));
// iPad 上 UIActionSheet 需要 popover 锚点，否则在 iOS 8~10 横屏/分栏下可能崩溃或错位。
void ZCShowActionSheet(UIActionSheet *sheet, UIView *anchorView);
// 保存图片到相册：内部持有回调对象直到系统回调，避免页面提前释放导致 delegate 悬空闪退。
void ZCSaveImageToAlbum(UIImage *image, void (^completion)(NSError *error));

// 键盘形态变化通知名（iOS 5+ 才有系统常量）。用字符串字面量声明，避免在 iOS 4 上硬链接缺失符号；
// iPad 旋转、拆分/浮动键盘只发该通知，不补监听会导致输入栏停留在旧键盘高度。
extern NSString * const ZCKeyboardWillChangeFrameNotificationName;

// Conversation keys: private chats use the raw user ID, groups use "group_<id>".
NSString *ZCGroupChatKey(NSString *groupID);
BOOL ZCIsGroupChatKey(NSString *key);
NSString *ZCChatIDFromKey(NSString *key);
