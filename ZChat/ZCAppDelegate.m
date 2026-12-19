#import "ZCAppDelegate.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCSession.h"
#import "ZCChatClient.h"
#import "ZCLoginViewController.h"
#import "ZCContactsViewController.h"
#import "ZCAddressBookViewController.h"
#import "ZCDiscoverViewController.h"
#import "ZCSettingsViewController.h"
#import "ZCImageLoader.h"
#import "ZCBootTrace.h"

@implementation ZCAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    ZCBootTrace(@"app_didFinishLaunching_begin");
    [ZCSession sharedSession];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor whiteColor];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(accountDidChange:)
                                                 name:ZCChatClientDidChangeAccountNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(sessionDidExpire:)
                                                 name:ZCChatClientSessionExpiredNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidChange:)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];

    ZCChatClient *client = [ZCChatClient sharedClient];
    BOOL hasSession = [client hasSavedSession];
    ZCBootTrace(hasSession ? @"app_hasSavedSession_yes" : @"app_hasSavedSession_no");
    if (hasSession) {
        UIViewController *splash = [[UIViewController alloc] init];
        splash.view.backgroundColor = [UIColor whiteColor];
        self.window.rootViewController = splash;
        [self.window makeKeyAndVisible];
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
        [self.window makeKeyAndVisible];
    }
    ZCBootTrace(@"app_didFinishLaunching_end");
    return YES;
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
    [[ZCImageLoader sharedLoader] clearMemoryCache];
}

- (void)themeDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *root = self.window.rootViewController;
        if ([root isKindOfClass:[UITabBarController class]]) {
            UITabBarController *tab = (UITabBarController *)root;
            ZCApplyTabBarAppearance(tab.tabBar);
            for (UIViewController *vc in tab.viewControllers) {
                if ([vc isKindOfClass:[UINavigationController class]]) {
                    ZCApplyNavigationBarAppearance(((UINavigationController *)vc).navigationBar);
                }
            }
        } else if ([root isKindOfClass:[UINavigationController class]]) {
            ZCApplyNavigationBarAppearance(((UINavigationController *)root).navigationBar);
        }
    });
}

- (UINavigationController *)navigationControllerWithRoot:(UIViewController *)root title:(NSString *)title icon:(NSString *)iconName tag:(NSInteger)tag {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:root];
    UIImage *icon = [UIImage imageNamed:iconName];
    if (ZCIsFlatStyle() && [icon respondsToSelector:@selector(imageWithRenderingMode:)]) {
        icon = [icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    nav.tabBarItem = [[UITabBarItem alloc] initWithTitle:title image:icon tag:tag];
    ZCApplyNavigationBarAppearance(nav.navigationBar);
    return nav;
}

- (void)showLoginInterfaceAnimated:(BOOL)animated {
    if ([self.window.rootViewController isKindOfClass:[ZCLoginViewController class]]) {
        return;
    }
    // Keep the login screen as a plain root view controller. Pushing it
    // through UINavigationController and calling setNavigationBarHidden:
    // before first layout is known to crash on iOS 6.
    ZCLoginViewController *login = [[ZCLoginViewController alloc] init];
    ZCBootTrace(@"app_showLogin_setRoot");
    self.window.rootViewController = login;
}

- (void)showMainInterfaceAnimated:(BOOL)animated {
    if ([self.window.rootViewController isKindOfClass:[UITabBarController class]]) {
        return;
    }
    ZCBootTrace(@"app_showMain_begin");
    UINavigationController *messagesNav = [self navigationControllerWithRoot:[[ZCContactsViewController alloc] init] title:@"消息" icon:@"tab_messages" tag:0];
    UINavigationController *contactsNav = [self navigationControllerWithRoot:[[ZCAddressBookViewController alloc] init] title:@"联系人" icon:@"tab_contacts" tag:1];
    UINavigationController *discoverNav = [self navigationControllerWithRoot:[[ZCDiscoverViewController alloc] init] title:@"发现" icon:@"tab_discover" tag:2];
    UINavigationController *meNav = [self navigationControllerWithRoot:[[ZCSettingsViewController alloc] init] title:@"我" icon:@"tab_me" tag:3];

    UITabBarController *tab = [[UITabBarController alloc] init];
    tab.viewControllers = @[messagesNav, contactsNav, discoverNav, meNav];
    ZCApplyTabBarAppearance(tab.tabBar);
    self.window.rootViewController = tab;
    ZCBootTrace(@"app_showMain_end");
}

- (void)accountDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        ZCBootTrace(@"app_accountDidChange");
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
