#import <UIKit/UIKit.h>

// 巨博发布页：模态全屏发布器，iOS 6 风格（底部滑入，自带导航栏）
@interface ZCJuboComposeViewController : UIViewController

// 发布成功或取消后回调；published 表示是否真的发出了一条
@property (nonatomic, copy) void (^completion)(BOOL published);

@end
