#import <UIKit/UIKit.h>

// Drop-in UIAlertView replacement for alerts that use
// UIAlertViewStylePlainTextInput. iOS 5+ uses the native alert; iOS 4
// renders a lightweight custom text-input dialog because UIAlertView
// only gained text-field support in iOS 5.
@interface ZCLegacyTextInputAlertView : UIAlertView
@end
