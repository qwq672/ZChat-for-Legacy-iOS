#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

extern NSString * const ZCThemeDidChangeNotification;

BOOL ZCIsFlatStyle(void);
BOOL ZCIsDarkModeEnabled(void);
void ZCSetDarkModeEnabled(BOOL enabled);

UIColor *ZCColorFromHex(unsigned int hex);
UIColor *ZCPrimaryBlueColor(void);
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

void ZCApplyNavigationBarAppearance(UINavigationBar *bar);
void ZCApplyTabBarAppearance(UITabBar *tabBar);
void ZCApplyCardAppearance(UIView *view);

void ZCConfigureViewControllerForBars(UIViewController *viewController);
void ZCShowAlert(NSString *title, NSString *message);

NSString *ZCInitialForName(NSString *name);
UIColor *ZCAvatarColorForName(NSString *name);

@interface ZCHUD : NSObject
+ (void)showWithText:(NSString *)text;
+ (void)hide;
@end
