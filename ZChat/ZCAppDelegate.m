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
// iPad 双栏初始化自愈标记：若上次在构建/显示双栏阶段闪退，下次自动降级为单栏导航。
static NSString * const kZCIPadSplitPendingDefaultsKey = @"zchat.boot.ipadSplitPending";

// iPad 详情栏占位页：提示文字随分栏宽度/横竖屏实时居中，避免硬编码坐标在横屏下偏左。
@interface ZCIPadPlaceholderViewController : UIViewController
@end

@implementation ZCIPadPlaceholderViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"ZChat";
    self.view.backgroundColor = ZCLightBackgroundColor();
    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(0.0, 0.0, 320.0, 80.0)];
    hint.tag = 9301;
    hint.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                            UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    hint.backgroundColor = [UIColor clearColor];
    hint.textColor = ZCMutedTextColor();
    hint.font = [UIFont systemFontOfSize:17.0];
    hint.textAlignment = NSTextAlignmentCenter;
    hint.text = @"从左侧选择一段会话";
    [self.view addSubview:hint];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UILabel *hint = (UILabel *)[self.view viewWithTag:9301];
    if ([hint isKindOfClass:[UILabel class]]) {
        hint.center = CGPointMake(self.view.bounds.size.width / 2.0, self.view.bounds.size.height / 2.0);
    }
}
@end

static const NSInteger kZCAlertTagSpecialCare = 8801;
static const NSInteger kZCAlertTagCareExtend = 8802;
static const NSInteger kZCAlertTagMuteNotice = 8803;

@interface ZCAppDelegate () <UISplitViewControllerDelegate, UIAlertViewDelegate>
@property (nonatomic, strong) UIAlertView *careAlertView;
@property (nonatomic, copy) NSString *careAlertPeerID;
@property (nonatomic, strong) UIAlertView *careExtendAlertView;
@property (nonatomic, copy) NSString *careExtendPeerID;
@property (nonatomic, copy) NSString *careExtendName;
@property (nonatomic, strong) UIAlertView *muteNoticeAlertView;
@end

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
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleSpecialCareAlertNotification:)
                                                 name:ZCSpecialCareAlertNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleCareExtendPromptNotification:)
                                                 name:ZCSpecialCareExtendPromptNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleServiceNoticeNotification:)
                                                 name:ZCServiceNoticeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleMuteStateNotification:)
                                                 name:ZCServiceMuteStateDidChangeNotification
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
        // iPad 下 tab.viewControllers[0] 是 UISplitViewController，不能直接找第一个 UINavigationController
        //（否则会误中第二个 Tab 的联系人导航栈）。消息入口可能是 messagesNav 或 split。
        UINavigationController *nav = nil;
        UISplitViewController *messagesSplit = nil;
        for (UIViewController *vc in tab.viewControllers) {
            if ([vc isKindOfClass:[UISplitViewController class]]) {
                messagesSplit = (UISplitViewController *)vc;
                NSArray *columns = messagesSplit.viewControllers;
                if (columns.count > 0 && [columns[0] isKindOfClass:[UINavigationController class]]) {
                    nav = (UINavigationController *)columns[0];
                }
                break;
            }
            if ([vc isKindOfClass:[UINavigationController class]] && vc.tabBarItem.tag == 0) {
                nav = (UINavigationController *)vc;
                break;
            }
        }
        if (!nav) {
            return;
        }
        tab.selectedViewController = (messagesSplit ?: (UIViewController *)nav);
        ZCChatViewController *chat = [[ZCChatViewController alloc] initWithPeerID:peerID peerName:peerName];
        if (messagesSplit) {
            UINavigationController *detailNav = [[UINavigationController alloc] initWithRootViewController:chat];
            ZCApplyNavigationBarAppearance(detailNav.navigationBar);
            messagesSplit.viewControllers = @[nav, detailNav];
        } else {
            chat.hidesBottomBarWhenPushed = YES;
            [nav popToRootViewControllerAnimated:NO];
            [nav pushViewController:chat animated:NO];
        }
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

- (void)handleServiceNoticeNotification:(NSNotification *)notification {
    NSString *msg = ZCStringValue(notification.userInfo[ZCErrorMessageKey]);
    if (msg.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (msg.length <= 12) [ZCHUD showToastWithText:msg];
        else ZCShowAlert(@"提示", msg);
    });
}

- (void)handleMuteStateNotification:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        id<ZCChatService> service = [ZCChatClient sharedClient].service;
        if (!service.accountMuted || self.muteNoticeAlertView) return;
        if (![self.window.rootViewController isKindOfClass:[UITabBarController class]]) return;
        NSString *until = service.muteUntilText.length > 0 ? service.muteUntilText : @"—";
        NSString *reason = service.muteReasonText.length > 0 ? service.muteReasonText : @"—";
        NSString *msg = [NSString stringWithFormat:@"解除时间：%@\n原因：%@", until, reason];
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"账号已被禁言"
                                                        message:msg
                                                       delegate:self
                                              cancelButtonTitle:@"我知道了"
                                              otherButtonTitles:nil];
        alert.tag = kZCAlertTagMuteNotice;
        self.muteNoticeAlertView = alert;
        [alert show];
    });
}

- (void)handleSpecialCareAlertNotification:(NSNotification *)notification {
    NSString *uid = ZCStringValue(notification.userInfo[@"uid"]);
    NSString *name = ZCStringValue(notification.userInfo[@"name"]);
    if (uid.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
            UILocalNotification *local = [[UILocalNotification alloc] init];
            local.alertBody = [NSString stringWithFormat:@"特别关心：%@ 给你发来一条消息", name.length > 0 ? name : @"好友"];
            local.alertAction = @"查看";
            local.soundName = UILocalNotificationDefaultSoundName;
            local.userInfo = @{@"peerID": uid};
            [[UIApplication sharedApplication] presentLocalNotificationNow:local];
            return;
        }
        [self showSpecialCareAlertForUID:uid name:name];
    });
}

- (void)showSpecialCareAlertForUID:(NSString *)uid name:(NSString *)name {
    if (self.careAlertView) return;
    self.careAlertPeerID = uid;
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"特别关心"
                                                    message:[NSString stringWithFormat:@"%@ 给你发来一条消息", name.length > 0 ? name : @"好友"]
                                                   delegate:self
                                          cancelButtonTitle:@"忽略"
                                          otherButtonTitles:@"查看", nil];
    alert.tag = kZCAlertTagSpecialCare;
    self.careAlertView = alert;
    [alert show];
}

- (void)handleCareExtendPromptNotification:(NSNotification *)notification {
    NSString *uid = ZCStringValue(notification.userInfo[@"uid"]);
    NSString *name = ZCStringValue(notification.userInfo[@"name"]);
    NSInteger cost = [notification.userInfo[@"cost"] integerValue];
    NSInteger balance = [notification.userInfo[@"balance"] integerValue];
    if (uid.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.careExtendAlertView) return;
        if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
            [self handleSpecialCareAlertNotification:notification];
            return;
        }
        self.careExtendPeerID = uid;
        self.careExtendName = name;
        NSString *msg = [NSString stringWithFormat:@"消耗 %ld Z积分，增加 10 次特别关心推送？\n你当前有 %ld Z积分。\n不续费的话，本条提醒不再弹出。",
                         (long)cost, (long)balance];
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"特别关心次数已用完"
                                                        message:msg
                                                       delegate:self
                                              cancelButtonTitle:@"不续费"
                                              otherButtonTitles:@"续 10 次", nil];
        alert.tag = kZCAlertTagCareExtend;
        self.careExtendAlertView = alert;
        [alert show];
    });
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (alertView.tag == kZCAlertTagSpecialCare && buttonIndex != alertView.cancelButtonIndex) {
        NSString *uid = self.careAlertPeerID;
        if (uid.length > 0) [self openChatForPeerFromNotification:uid attempts:0];
    } else if (alertView.tag == kZCAlertTagCareExtend && buttonIndex == 1) {
        NSString *uid = self.careExtendPeerID;
        NSString *name = self.careExtendName;
        id<ZCChatService> service = [ZCChatClient sharedClient].service;
        [ZCHUD showWithText:@"正在续费…"];
        [service extendCarePushesWithCompletion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"续费失败", error.localizedDescription ?: @"请稍后重试");
                return;
            }
            [self showSpecialCareAlertForUID:uid name:name];
        }];
    }
}

- (void)alertView:(UIAlertView *)alertView didDismissWithButtonIndex:(NSInteger)buttonIndex {
    if (alertView == self.careAlertView) self.careAlertView = nil;
    if (alertView == self.careExtendAlertView) self.careExtendAlertView = nil;
    if (alertView == self.muteNoticeAlertView) self.muteNoticeAlertView = nil;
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

static BOOL ZCTabBarContainsSplit(UIViewController *controller) {
    if (![controller isKindOfClass:[UITabBarController class]]) {
        return NO;
    }
    for (UIViewController *vc in ((UITabBarController *)controller).viewControllers) {
        if ([vc isKindOfClass:[UISplitViewController class]]) {
            return YES;
        }
    }
    return NO;
}

- (void)switchRootViewController:(UIViewController *)controller animated:(BOOL)animated {
    if (!controller) {
        return;
    }
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self switchRootViewController:controller animated:animated];
        });
        return;
    }
    // iOS 8~10 上在 window 转场动画中安装或卸载含 UISplitViewController 的 TabBar，
    // 可能与分栏首次布局/释放冲突导致「看见启动图后闪退」，此时直接替换 root 更稳。
    BOOL hasEmbeddedSplit = ZCTabBarContainsSplit(controller) ||
                            ZCTabBarContainsSplit(self.window.rootViewController);
    BOOL canAnimate = animated && !hasEmbeddedSplit && self.window.rootViewController != nil && self.window.isKeyWindow;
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
    UINavigationController *messagesNav = [self navigationControllerWithRoot:contacts title:@"消息" icon:@"qq_tab_chats" tag:0];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    BOOL ipadSplitPending = [defaults boolForKey:kZCIPadSplitPendingDefaultsKey];
    BOOL usedIPadSplit = NO;
    // iOS 8 之前 UISplitViewController 只能作为 window 的根控制器，嵌入 UITabBarController
    // 会直接抛异常导致 iPad 启动闪退；仅 iOS 8+ 允许嵌套分栏。
    BOOL ipadSupportsEmbeddedSplit = [[[UIDevice currentDevice] systemVersion] floatValue] >= 8.0;
    if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad &&
        ipadSupportsEmbeddedSplit && !ipadSplitPending) {
        usedIPadSplit = YES;
        // iPad 消息页使用真正的双栏：会话列表常驻，右侧独立聊天导航栈。
        // 先在偏好中留下待完成标记，双栏构建并展示完成后清除；若中途在 iOS 8~10 闪退，
        // 下次启动自动降级为单栏，保证用户能正常进入 App。
        [defaults setBool:YES forKey:kZCIPadSplitPendingDefaultsKey];
        [defaults synchronize];
        ZCIPadPlaceholderViewController *placeholder = [[ZCIPadPlaceholderViewController alloc] init];
        UINavigationController *detailNav = [[UINavigationController alloc] initWithRootViewController:placeholder];
        ZCApplyNavigationBarAppearance(detailNav.navigationBar);        UISplitViewController *split = [[UISplitViewController alloc] init];
        split.delegate = self;
        // iOS 8+ 自动显示模式：用 respondsToSelector + objc_msgSend 调用，
        // 避免在 iOS 7.1 SDK 中硬链接 iOS 8 新增的枚举/方法符号。
        if ([split respondsToSelector:@selector(setPreferredDisplayMode:)]) {
            ((void (*)(id, SEL, NSInteger))objc_msgSend)(split, @selector(setPreferredDisplayMode:), 0);
        }
        split.viewControllers = @[messagesNav, detailNav];
        // 不能与 messagesNav 共享同一个 UITabBarItem 实例，否则 iOS 8 的 TabBar 可能异常。
        UIImage *tabIcon = [UIImage imageNamed:@"qq_tab_chats"];
        if (ZCIsFlatStyle() && [tabIcon respondsToSelector:@selector(imageWithRenderingMode:)]) {
            tabIcon = [tabIcon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
        split.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"消息" image:tabIcon tag:0];
        messagesItem = split;
        // 注意：待完成标记必须保留到根视图真正挂载完成之后才能清除。
    } else {
        if (ipadSplitPending) {
            ZCBootTrace(@"app_ipad_split_fallback_single_column");
            [defaults setBool:NO forKey:kZCIPadSplitPendingDefaultsKey];
            [defaults synchronize];
        }
        messagesItem = messagesNav;
    }
    UINavigationController *contactsNav = [self navigationControllerWithRoot:[[ZCAddressBookViewController alloc] init] title:@"联系人" icon:@"qq_tab_buddy" tag:1];
    UINavigationController *discoverNav = [self navigationControllerWithRoot:[[ZCDiscoverViewController alloc] init] title:@"发现" icon:@"qq_tab_more" tag:2];
    UINavigationController *meNav = [self navigationControllerWithRoot:[[ZCSettingsViewController alloc] init] title:@"我" icon:@"qq_tab_me" tag:3];

    UITabBarController *tab = [[UITabBarController alloc] init];
    tab.viewControllers = @[messagesItem, contactsNav, discoverNav, meNav];
    ZCApplyTabBarAppearance(tab.tabBar);
    [self switchRootViewController:tab animated:animated];
    if (usedIPadSplit) {
        // 延后到主界面稳定显示后再清除：覆盖启动后首轮布局/加载阶段的闪退，
        // 若这期间崩溃，下次冷启动仍会自动降级单栏保证可进入 App。
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [defaults setBool:NO forKey:kZCIPadSplitPendingDefaultsKey];
            [defaults synchronize];
        });
        ZCBootTrace(@"app_ipad_split_root_attached");
    }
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
        BOOL isBanned = [message rangeOfString:@"封禁"].location != NSNotFound;
        ZCShowAlert(isBanned ? @"账号已被封禁" : @"登录已过期", message.length > 0 ? message : @"登录已过期，请重新登录");
    });
}

#pragma mark - UISplitViewControllerDelegate (iOS 8+)

// 竖屏时收起空白详情栏；避免 iOS 8 默认 collapse 把详情导航栈压进会话列表引发异常。
- (BOOL)splitViewController:(UISplitViewController *)splitViewController
collapseSecondaryViewController:(UIViewController *)secondaryViewController
      ontoPrimaryViewController:(UIViewController *)primaryViewController {
    return YES;
}

@end
