#import <UIKit/UIKit.h>

// 小程序新建/编辑页（仅支持单文件 HTML；
// 多文件小程序仅能查看，需前往网页端编辑——原生 TLS 问题）
@interface ZCMiniAppEditViewController : UIViewController

// 传 nil 为新建；传列表项字典为编辑（会自动拉取详情判断单/多文件）
- (instancetype)initWithAppInfo:(NSDictionary *)appInfo;

// 保存成功后回调（用于列表刷新）
@property (nonatomic, copy) void (^onSaved)(void);

@end
