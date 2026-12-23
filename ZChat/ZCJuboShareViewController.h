#import <UIKit/UIKit.h>

@class ZCJuboPost;

// 巨博转发会话选择页：把官方 __zchat_jubo_card JSON 作为 text 消息发到私聊或群聊。
@interface ZCJuboShareViewController : UIViewController

- (instancetype)initWithPost:(ZCJuboPost *)post;
- (instancetype)initWithCardJSON:(NSString *)cardJSON title:(NSString *)title;

@end
