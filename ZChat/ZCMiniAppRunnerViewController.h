#import <UIKit/UIKit.h>

// 小程序运行页：UIWebView 全屏运行，支持刷新/举报/删除
@interface ZCMiniAppRunnerViewController : UIViewController

// appDict 来自 miniapps_list 列表项（需含 rid、name，可选 id、mine 标记由调用方传入）
- (instancetype)initWithAppInfo:(NSDictionary *)appInfo isMine:(BOOL)isMine;

@end
