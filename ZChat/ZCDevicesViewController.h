#import <UIKit/UIKit.h>

// 登录设备管理：列出当前账号的登录设备，并支持验证密码后下线其它设备。
// 在线模式对接官方 list_devices / kick_device；离线演示模式使用本地数据。
@interface ZCDevicesViewController : UIViewController
@end
