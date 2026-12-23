#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

extern NSString * const ZCThemeDidChangeNotification;

BOOL ZCIsFlatStyle(void);
BOOL ZCIsDarkModeEnabled(void);
void ZCSetDarkModeEnabled(BOOL enabled);

// 站点公告开关（「我」页面可永久关闭/打开）
BOOL ZCNoticeEnabled(void);
void ZCSetNoticeEnabled(BOOL enabled);

// 后台消息提醒开关（VoIP 保活时的本地通知）
BOOL ZCMessageNotificationsEnabled(void);
void ZCSetMessageNotificationsEnabled(BOOL enabled);

UIColor *ZCColorFromHex(unsigned int hex);
UIColor *ZCPrimaryBlueColor(void);
UIColor *ZCNavigationBarTitleColor(void);
void ZCApplyStatusBarAppearance(void);
UIColor *ZCLightBackgroundColor(void);
UIColor *ZCTextColor(void);
UIColor *ZCMutedTextColor(void);
UIColor *ZCOnlineGreenColor(void);
UIColor *ZCWarningRedColor(void);
UIColor *ZCSurfaceColor(void);
UIColor *ZCSeparatorColor(void);
UIColor *ZCInputBarColor(void);
UIColor *ZCBannerBackgroundColor(void);
UIColor *ZCBannerTextColor(void);
UIColor *ZCBubbleIncomingColor(void);
UIColor *ZCBubbleBorderColor(void);
UIColor *ZCBubbleRecalledColor(void);

// iOS 6 拟物风格：带高光、顶部亮线、底部暗线的纵向渐变图（可用于导航栏、标签栏、按钮背景）
unsigned int ZCShadedHex(unsigned int hex, NSInteger delta);
UIImage *ZCGlossyGradientImage(unsigned int topHex, unsigned int bottomHex, CGFloat height);
// iOS 5/6 拟物「凹槽」输入框背景：描边 + 轻微顶部内阴影，可拉伸；深色模式自动适配
// capsule 仅用于单行；多行必须回到小圆角，避免文字被弧形边缘遮挡。
UIImage *ZCInsetFieldBackgroundImage(void);
UIImage *ZCInsetFieldBackgroundImageForCapsule(BOOL capsule);
// iOS 5/6 拟物输入栏底条：细金属渐变 + 顶/底边线，不带半透明高光遮罩
UIImage *ZCInputBarBackgroundImage(void);
// iOS 5/6 兼容的图标染色（iOS 7+ 的 imageWithRenderingMode 不可用时的替代）
UIImage *ZCTintedImage(UIImage *image, UIColor *color);
// iOS 5/6 列表单元格拟物化：顶部亮线 + 底部暗线 + 蓝色渐变选中背景
void ZCApplySkeuoCellAppearance(UITableViewCell *cell);
// iOS 5/6 圆角拟物按钮底图（带玻璃高光与边缘亮线，可拉伸）与银色/彩色拟物按钮统一外观
UIImage *ZCSkeuoRoundedGradientImage(unsigned int topHex, unsigned int bottomHex, CGFloat height, CGFloat radius);
UIImage *ZCSkeuoCardBackgroundImage(void);
void ZCStyleSkeuoButton(UIButton *button, unsigned int baseHex, BOOL lightText);

void ZCApplyNavigationBarAppearance(UINavigationBar *bar);
void ZCApplyTabBarAppearance(UITabBar *tabBar);
void ZCApplyCardAppearance(UIView *view);

void ZCConfigureViewControllerForBars(UIViewController *viewController);
void ZCShowAlert(NSString *title, NSString *message);

NSString *ZCInitialForName(NSString *name);
UIColor *ZCAvatarColorForName(NSString *name);

@interface ZCHUD : NSObject
+ (void)showWithText:(NSString *)text;
// 轻提示：不带转圈，短暂停留后自动消失，用于“已发布”这类结果反馈。
+ (void)showToastWithText:(NSString *)text;
+ (void)hide;
@end
