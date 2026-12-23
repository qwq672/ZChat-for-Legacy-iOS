#import "ZCMiniAppRunnerViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCLegacyTextInputAlertView.h"
#import "ZCJuboShareViewController.h"

@interface ZCMiniAppRunnerViewController () <UIWebViewDelegate, UIActionSheetDelegate, UIAlertViewDelegate>
@property (nonatomic, copy) NSDictionary *appInfo;
@property (nonatomic, assign) BOOL isMine;
@property (nonatomic, strong) UIWebView *webView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) BOOL loadedOnce;
@property (nonatomic, assign) BOOL isFav;
@end

@implementation ZCMiniAppRunnerViewController

- (instancetype)initWithAppInfo:(NSDictionary *)appInfo isMine:(BOOL)isMine {
    self = [super init];
    if (self) {
        self.hidesBottomBarWhenPushed = YES;
        self.appInfo = [appInfo isKindOfClass:[NSDictionary class]] ? appInfo : @{};
        self.isMine = isMine;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    NSString *name = ZCStringValue(self.appInfo[@"name"]);
    self.title = name.length > 0 ? name : @"小程序";
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"更多"
                                                                              style:UIBarButtonItemStyleBordered
                                                                             target:self
                                                                             action:@selector(moreTapped)];

    self.webView = [[UIWebView alloc] initWithFrame:self.view.bounds];
    self.webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.webView.delegate = self;
    self.webView.backgroundColor = [UIColor whiteColor];
    self.webView.scalesPageToFit = YES;
    [self.view addSubview:self.webView];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    self.spinner.hidesWhenStopped = YES;
    self.spinner.center = CGPointMake(self.view.bounds.size.width / 2.0, self.view.bounds.size.height / 2.0);
    self.spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                                    UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [self.view addSubview:self.spinner];

    [self loadApp];
    [self loadFavState];
}

- (void)loadFavState {
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service fetchMiniAppsWithFavsCompletion:^(NSArray *mine, NSArray *all, NSArray *favs, NSError *error) {
        ZCMiniAppRunnerViewController *strongSelf = [weakSelf object];
        if (!strongSelf || error) return;
        strongSelf.isFav = [favs containsObject:rid];
    }];
}

- (void)toggleFav {
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    if (!service || rid.length == 0) return;
    BOOL target = !self.isFav;
    [ZCHUD showWithText:target ? @"收藏中…" : @"取消中…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service setMiniAppFavoriteWithRID:rid fav:target completion:^(NSArray *favs, NSError *error) {
        ZCMiniAppRunnerViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"操作失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        strongSelf.isFav = target;
        [ZCHUD showToastWithText:target ? @"已收藏" : @"已取消收藏"];
    }];
}

- (void)shareCurrentApp {
    NSString *json = ZCMiniAppCardJSONForApp(self.appInfo);
    if (json.length == 0) {
        ZCShowAlert(@"无法分享", @"小程序数据不完整");
        return;
    }
    ZCJuboShareViewController *share = [[ZCJuboShareViewController alloc] initWithCardJSON:json title:@"分享小程序"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:share];
    ZCApplyNavigationBarAppearance(nav.navigationBar);
    ZCPresentModalController(self, nav, YES);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.webView stopLoading];
    self.webView.delegate = nil;
}

#pragma mark - 加载

- (void)loadApp {
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service || rid.length == 0) {
        ZCShowAlert(@"无法打开", @"小程序数据不完整");
        return;
    }
    // 直接加载服务端托管入口：单文件/多文件小程序都能跑，
    // 页面自带 iOS 6 兼容 polyfill（与 AppDoge 小程序运行页同一入口）
    [self.spinner startAnimating];
    [service touchMiniAppWithRID:rid];
    self.loadedOnce = YES;
    NSString *urlString = [NSString stringWithFormat:@"https://zchat.appdoge.cn/miniapp.php?rid=%@", rid];
    [self.webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:urlString]]];
}

#pragma mark - 更多

- (void)moreTapped {
    UIActionSheet *sheet = [[UIActionSheet alloc] init];
    sheet.delegate = self;
    [sheet addButtonWithTitle:@"刷新"];
    [sheet addButtonWithTitle:self.isFav ? @"取消收藏" : @"收藏"];
    [sheet addButtonWithTitle:@"分享给朋友"];
    [sheet addButtonWithTitle:@"在浏览器打开"];
    if (self.isMine) {
        [sheet addButtonWithTitle:@"删除"];
        sheet.destructiveButtonIndex = sheet.numberOfButtons - 1;
    } else {
        [sheet addButtonWithTitle:@"举报"];
        sheet.destructiveButtonIndex = sheet.numberOfButtons - 1;
    }
    [sheet addButtonWithTitle:@"取消"];
    sheet.cancelButtonIndex = sheet.numberOfButtons - 1;
    ZCShowActionSheet(sheet, self.view);
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == actionSheet.cancelButtonIndex) return;
    NSString *title = [actionSheet buttonTitleAtIndex:buttonIndex];
    if ([title isEqualToString:@"收藏"] || [title isEqualToString:@"取消收藏"]) {
        [self toggleFav];
    } else if ([title isEqualToString:@"分享给朋友"]) {
        [self shareCurrentApp];
    } else if ([title isEqualToString:@"刷新"]) {
        if (self.loadedOnce) {
            [self.webView reload];
        } else {
            [self loadApp];
        }
    } else if ([title isEqualToString:@"在浏览器打开"]) {
        // AppDoge 免登录落地页，Safari 里可直接运行
        NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://appdoge.cn/mini/%@", rid]];
        if (url && ![[UIApplication sharedApplication] openURL:url]) {
            ZCShowAlert(@"无法打开", @"请检查网络后重试");
        }
    } else if ([title isEqualToString:@"举报"]) {
        UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"举报小程序"
                                                        message:@"可填写举报理由（选填）"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                              otherButtonTitles:@"提交", nil];
        alert.alertViewStyle = UIAlertViewStylePlainTextInput;
        [alert show];
    } else if ([title isEqualToString:@"删除"]) {
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"删除这个小程序？"
                                                        message:@"删除后无法恢复"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                              otherButtonTitles:@"删除", nil];
        [alert show];
    }
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == alertView.cancelButtonIndex) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    BOOL isReport = [alertView isKindOfClass:[ZCLegacyTextInputAlertView class]] &&
                    alertView.alertViewStyle == UIAlertViewStylePlainTextInput;
    if (isReport) {
        NSString *reason = [[alertView textFieldAtIndex:0] text];
        [ZCHUD showWithText:@"提交中…"];
        [service reportMiniAppWithRID:rid reason:reason completion:^(NSError *error) {
            if (error) {
                [ZCHUD hide];
                ZCShowAlert(@"举报失败", error.localizedDescription ?: @"请稍后重试");
                return;
            }
            [ZCHUD showToastWithText:@"举报已提交"];
        }];
    } else {
        NSString *appID = ZCStringValue(self.appInfo[@"id"]);
        if (appID.length == 0) {
            ZCShowAlert(@"删除失败", @"小程序数据不完整");
            return;
        }
        [ZCHUD showWithText:@"删除中…"];
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        [service deleteMiniAppWithID:appID completion:^(NSError *error) {
            ZCMiniAppRunnerViewController *strongSelf = [weakSelf object];
            if (!strongSelf) return;
            if (error) {
                [ZCHUD hide];
                ZCShowAlert(@"删除失败", error.localizedDescription ?: @"请稍后重试");
                return;
            }
            [ZCHUD showToastWithText:@"已删除"];
            [strongSelf.navigationController popViewControllerAnimated:YES];
        }];
    }
}

#pragma mark - UIWebViewDelegate

- (void)webViewDidFinishLoad:(UIWebView *)webView {
    [self.spinner stopAnimating];
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error {
    [self.spinner stopAnimating];
    // 忽略取消类错误（用户中途返回等）
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) {
        return;
    }
}

@end
