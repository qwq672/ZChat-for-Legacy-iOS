#import "ZCAppDelegate.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCSession.h"
#import "ZCChatClient.h"
#import "ZCLoginViewController.h"
#import "ZCContactsViewController.h"
#import "ZCBootTrace.h"

@implementation ZCAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    ZCBootTrace(@"app_didFinishLaunching_begin");
    [ZCSession sharedSession];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor whiteColor];
    [self.window makeKeyAndVisible];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(accountDidChange:)
                                                 name:ZCChatClientDidChangeAccountNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(sessionDidExpire:)
                                                 name:ZCChatClientSessionExpiredNotification
                                               object:nil];

    ZCChatClient *client = [ZCChatClient sharedClient];
    BOOL hasSession = [client hasSavedSession];
    ZCBootTrace(hasSession ? @"app_hasSavedSession_yes" : @"app_hasSavedSession_no");
    if (hasSession) {
        UIViewController *splash = [[UIViewController alloc] init];
        splash.view.backgroundColor = [UIColor whiteColor];
        self.window.rootViewController = splash;
        [ZCHUD showWithText:@"正在恢复登录…"];
        [client restoreSessionWithCompletion:^(NSError *error) {
            [ZCHUD hide];
            if ([ZCChatClient sharedClient].service == nil) {
                [self showLoginInterfaceAnimated:YES];
            }
            if (error) {
                ZCShowAlert(@"自动登录失败", error.localizedDescription ?: @"请重新登录");
            }
        }];
    } else {
        [self showLoginInterfaceAnimated:NO];
    }
    ZCBootTrace(@"app_didFinishLaunching_end");
    return YES;
}

- (UINavigationController *)currentNavigationController {
    if ([self.window.rootViewController isKindOfClass:[UINavigationController class]]) {
        return (UINavigationController *)self.window.rootViewController;
    }
    return nil;
}

- (void)showLoginInterfaceAnimated:(BOOL)animated {
    UINavigationController *nav = [self currentNavigationController];
    if (nav && [nav.viewControllers.firstObject isKindOfClass:[ZCLoginViewController class]]) {
        return;
    }
    ZCLoginViewController *login = [[ZCLoginViewController alloc] init];
    UINavigationController *loginNav = [[UINavigationController alloc] initWithRootViewController:login];
    [loginNav setNavigationBarHidden:YES animated:NO];
    ZCBootTrace(@"app_showLogin_setRoot");
    if (animated) {
        [UIView transitionWithView:self.window
                          duration:0.25
                           options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^{
                            self.window.rootViewController = loginNav;
                        }
                        completion:nil];
    } else {
        self.window.rootViewController = loginNav;
    }
}

- (void)showMainInterfaceAnimated:(BOOL)animated {
    UINavigationController *nav = [self currentNavigationController];
    if (nav && [nav.viewControllers.firstObject isKindOfClass:[ZCContactsViewController class]]) {
        return;
    }
    ZCContactsViewController *contacts = [[ZCContactsViewController alloc] init];
    UINavigationController *mainNav = [[UINavigationController alloc] initWithRootViewController:contacts];
    mainNav.navigationBar.translucent = NO;
    [mainNav setNavigationBarHidden:NO animated:NO];
    if (animated) {
        [UIView transitionWithView:self.window
                          duration:0.25
                           options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^{
                            self.window.rootViewController = mainNav;
                        }
                        completion:nil];
    } else {
        self.window.rootViewController = mainNav;
    }
}

- (void)accountDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([ZCChatClient sharedClient].service != nil) {
            [self showMainInterfaceAnimated:YES];
        } else {
            [self showLoginInterfaceAnimated:YES];
        }
    });
}

- (void)sessionDidExpire:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [ZCHUD hide];
        NSString *message = ZCStringValue(notification.userInfo[ZCErrorMessageKey]);
        ZCShowAlert(@"登录已过期", message.length > 0 ? message : @"登录已过期，请重新登录");
    });
}

@end
