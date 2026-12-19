#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

UIColor *ZCColorFromHex(unsigned int hex);
UIColor *ZCPrimaryBlueColor(void);
UIColor *ZCLightBackgroundColor(void);
UIColor *ZCTextColor(void);
UIColor *ZCMutedTextColor(void);
UIColor *ZCOnlineGreenColor(void);
UIColor *ZCWarningRedColor(void);

void ZCConfigureViewControllerForBars(UIViewController *viewController);
void ZCShowAlert(NSString *title, NSString *message);

NSString *ZCInitialForName(NSString *name);
UIColor *ZCAvatarColorForName(NSString *name);

@interface ZCHUD : NSObject
+ (void)showWithText:(NSString *)text;
+ (void)hide;
@end
