#import "ZCAppDelegate.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCSession.h"
#import "ZCChatClient.h"
#import "ZCChatService.h"
#import "ZCContact.h"
#import "ZCLoginViewController.h"
#import "ZCContactsViewController.h"
#import "ZCChatViewController.h"
#import "ZCAddressBookViewController.h"
#import "ZCDiscoverViewController.h"
#import "ZCSettingsViewController.h"
#import "ZCImageLoader.h"
#import "ZCBootTrace.h"
#import <objc/message.h>

static NSString * const kZCNoticeEnabledDefaultsKey = @"zchat.settings.noticeEnabled";
static NSString * const kZCNoticeSeenKeyDefaultsKey = @"zchat.settings.noticeSeenKey";

BOOL ZCNoticeEnabled(void) {
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kZCNoticeEnabledDefaultsKey] == nil) {
        return YES; // 默认开启
    }
    return [[NSUserDefaults standardUserDefaults] boolForKey:kZCNoticeEnabledDefaultsKey];
}

void ZCSetNoticeEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kZCNoticeEnabledDefaultsKey];
}

@implementation ZCAppDelegate

- (void)registerKeepAliveForOnlineService {
    // VoIP registration is not needed on the login screen and must not delay
    // or jeopardize cold start on legacy devices. Register only after login.
    if (![ZCChatClient sharedClient].service) return;
    UIApplication *application = [UIApplication sharedApplication];
    if (![application respondsToSelector:@selector(setKeepAliveTimeout:handler:)]) return;
    ZCBootTrace(@"app_keepalive_register_begin");
    [application setKeepAliveTimeout:600.0 handler:^{
        ZCChatClient *client = [ZCChatClient sharedClient];
        if (client.service && !client.service.connected) {
            [client.service refreshOnlineStatusWithCompletion:nil];
        }
    }];
    // iOS 8+ 本地通知需显式申请授权；用 NSClassFromString + objc_msgSend，避免在 iOS 7 以下硬链接新类符号导致 dyld 崩溃。
    Class settingsClass = NSClassFromString(@"UIUserNotificationSettings");
    if (settingsClass && [application respondsToSelector:@selector(registerUserNotificationSettings:)]) {
        id settings = ((id (*)(id, SEL, NSUInteger, NSArray *))objc_msgSend)(settingsClass, @selector(settingsForTypes:categories:), 7, nil);
        ((void (*)(id, SEL, id))objc_msgSend)(application, @selector(registerUserNotificationSettings:), settings);
    }
    ZCBootTrace(@"app_keepalive_register_end");
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    ZCBootTrace(@"app_didFinishLaunching_begin");
    ZCBootTrace(@"app_session_shared_begin");
    [ZCSession sharedSession];
    ZCBootTrace(@"app_session_shared_end");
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
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(maybeShowSiteNotice:)
                                                 name:ZCServiceContactsDidChangeNotification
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
            // 登录过期属于正常情况：静默回退到登录页即可，不再弹出吓人的「自动登录失败」。
            // 真正的网络 / 服务器异常才提示明确原因，并保留已保存 Cookie 供下次重试。
            if (error && error.code != ZCChatServiceErrorAuth && [ZCChatClient sharedClient].service == nil) {
                ZCShowAlert(@"自动登录失败", ZCLoginErrorMessageForError(error));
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

- (void)application:(UIApplication *)application didReceiveLocalNotification:(UILocalNotification *)notification {
    NSDictionary *userInfo = [notification.userInfo isKindOfClass:[NSDictionary class]] ? notification.userInfo : nil;
    NSString *peerID = [userInfo[@"peerID"] isKindOfClass:[NSString class]] ? userInfo[@"peerID"] : nil;
    if (peerID.length == 0) {
        return;
    }
    [self openChatForPeerFromNotification:peerID attempts:0];
}

- (void)openChatForPeerFromNotification:(NSString *)peerID attempts:(NSInteger)attempts {
    dispatch_async(dispatch_get_main_queue(), ^{
        id<ZCChatService> service = [ZCChatClient sharedClient].service;
        UIViewController *root = self.window.rootViewController;
        UITabBarController *tab = [root isKindOfClass:[UITabBarController class]] ? (UITabBarController *)root : nil;
        if (!service || !tab) {
            // 冷启动从通知进入时，自动登录尚未完成、主界面未建立，稍等重试。
            if (attempts < 20) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self openChatForPeerFromNotification:peerID attempts:attempts + 1];
                });
            }
            return;
        }
        NSString *peerName = peerID;
        for (ZCContact *contact in [service contacts]) {
            if ([contact.userID isEqualToString:peerID]) {
                peerName = contact.displayName.length > 0 ? contact.displayName : (contact.username.length > 0 ? contact.username : peerID);
                break;
            }
        }
        UINavigationController *nav = nil;
        for (UIViewController *vc in tab.viewControllers) {
            if ([vc isKindOfClass:[UINavigationController class]]) {
                nav = (UINavigationController *)vc;
                break;
            }
        }
        if (!nav) {
            return;
        }
        tab.selectedViewController = nav;
        [nav popToRootViewControllerAnimated:NO];
        ZCChatViewController *chat = [[ZCChatViewController alloc] initWithPeerID:peerID peerName:peerName];
        chat.hidesBottomBarWhenPushed = YES;
        [nav pushViewController:chat animated:NO];
    });
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    // 进入后台时申请一段额外时间完成在途收发；长期保活靠 keep-alive
    __block UIBackgroundTaskIdentifier task = [application beginBackgroundTaskWithExpirationHandler:^{
        [application endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (task != UIBackgroundTaskInvalid) {
            [application endBackgroundTask:task];
            task = UIBackgroundTaskInvalid;
        }
    });
}

// 站点公告：同一内容只弹一次，可在「我」页面永久关闭
- (void)maybeShowSiteNotice:(NSNotification *)notification {
    [self maybeShowSiteNoticeWithAttempt:0];
}

- (void)maybeShowSiteNoticeWithAttempt:(NSInteger)attempt {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!ZCNoticeEnabled()) return;
        NSString *notice = [ZCChatClient sharedClient].service.siteNotice;
        if (notice.length == 0) return;
        NSString *key = [NSString stringWithFormat:@"%lu", (unsigned long)notice.hash];
        NSString *seen = [[NSUserDefaults standardUserDefaults] stringForKey:kZCNoticeSeenKeyDefaultsKey];
        if ([seen isEqualToString:key]) return;
        // 只在主 Tab 界面稳定建立后再弹公告；登录转场/splash 阶段先延迟重试，避免弹窗被转场吞掉或压在错误窗口层上。
        if (![self.window.rootViewController isKindOfClass:[UITabBarController class]] ||
            self.window.rootViewController.view.window == nil) {
            if (attempt < 10) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self maybeShowSiteNoticeWithAttempt:attempt + 1];
                });
            }
            return;
        }
        [[NSUserDefaults standardUserDefaults] setObject:key forKey:kZCNoticeSeenKeyDefaultsKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
        ZCShowAlert(@"公告", notice);
    });
}

- (void)themeDidChange:(NSNotification *)notification {
    void (^apply)(void) = ^{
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
    };
    if ([NSThread isMainThread]) {
        apply();
    } else {
        dispatch_async(dispatch_get_main_queue(), apply);
    }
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

- (void)switchRootViewController:(UIViewController *)controller animated:(BOOL)animated {
    if (!controller) {
        return;
    }
    BOOL canAnimate = animated && self.window.rootViewController != nil && self.window.isKeyWindow;
    if (!canAnimate) {
        self.window.rootViewController = controller;
        return;
    }
    // 登录页 ↔ 主界面切换用交叉淡入，避免硬切突兀
    [UIView transitionWithView:self.window
                      duration:0.26
                       options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                    animations:^{
                        self.window.rootViewController = controller;
                    }
                    completion:nil];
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
    [self switchRootViewController:login animated:animated];
}

- (void)showMainInterfaceAnimated:(BOOL)animated {
    if ([self.window.rootViewController isKindOfClass:[UITabBarController class]]) {
        return;
    }
    ZCBootTrace(@"app_showMain_begin");
    UIViewController *messagesItem = nil;
    ZCContactsViewController *contacts = [[ZCContactsViewController alloc] init];
    UINavigationController *messagesNav = [self navigationControllerWithRoot:contacts title:@"消息" icon:@"tab_messages" tag:0];
    if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad) {
        // iPad 消息页使用真正的双栏：会话列表常驻，右侧独立聊天导航栈。
        UIViewController *placeholder = [[UIViewController alloc] init];
        placeholder.title = @"ZChat";
        placeholder.view.backgroundColor = ZCLightBackgroundColor();
        UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(20.0, 0.0, 320.0, 80.0)];
        hint.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        hint.center = CGPointMake(320.0, 240.0);
        hint.backgroundColor = [UIColor clearColor];
        hint.textColor = ZCMutedTextColor();
        hint.font = [UIFont systemFontOfSize:17.0];
        hint.textAlignment = NSTextAlignmentCenter;
        hint.text = @"从左侧选择一段会话";
        [placeholder.view addSubview:hint];
        UINavigationController *detailNav = [[UINavigationController alloc] initWithRootViewController:placeholder];
        ZCApplyNavigationBarAppearance(detailNav.navigationBar);
        UISplitViewController *split = [[UISplitViewController alloc] init];
        split.viewControllers = @[messagesNav, detailNav];
        split.tabBarItem = messagesNav.tabBarItem;
        messagesItem = split;
    } else {
        messagesItem = messagesNav;
    }
    UINavigationController *contactsNav = [self navigationControllerWithRoot:[[ZCAddressBookViewController alloc] init] title:@"联系人" icon:@"tab_contacts" tag:1];
    UINavigationController *discoverNav = [self navigationControllerWithRoot:[[ZCDiscoverViewController alloc] init] title:@"发现" icon:@"tab_discover" tag:2];
    UINavigationController *meNav = [self navigationControllerWithRoot:[[ZCSettingsViewController alloc] init] title:@"我" icon:@"tab_me" tag:3];

    UITabBarController *tab = [[UITabBarController alloc] init];
    tab.viewControllers = @[messagesItem, contactsNav, discoverNav, meNav];
    ZCApplyTabBarAppearance(tab.tabBar);
    [self switchRootViewController:tab animated:animated];
    ZCBootTrace(@"app_showMain_end");
}

- (void)accountDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        ZCBootTrace(@"app_accountDidChange");
        if ([ZCChatClient sharedClient].service != nil) {
            [self showMainInterfaceAnimated:YES];
            [self registerKeepAliveForOnlineService];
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
