#import "ZCMiniAppRunnerViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"

@interface ZCMiniAppRunnerViewController () <UIWebViewDelegate, UIActionSheetDelegate, UIAlertViewDelegate>
@property (nonatomic, copy) NSDictionary *appInfo;
@property (nonatomic, assign) BOOL isMine;
@property (nonatomic, strong) UIWebView *webView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) BOOL loadedOnce;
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
    [self.spinner startAnimating];
    [service touchMiniAppWithRID:rid];
    __weak ZCMiniAppRunnerViewController *weakSelf = self;
    [service fetchMiniAppDetailWithRID:rid completion:^(NSDictionary *detail, NSError *error) {
        ZCMiniAppRunnerViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf.spinner stopAnimating];
        if (error) {
            ZCShowAlert(@"打开失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        NSString *name = ZCStringValue(detail[@"name"]);
        if (name.length > 0) {
            strongSelf.title = name;
        }
        NSString *html = ZCStringValue(detail[@"html"]);
        if (html.length == 0) {
            // 多文件小程序暂不支持，引导到网页端
            ZCShowAlert(@"暂不支持", @"这个小程序由多个文件组成，请在网页端打开");
            return;
        }
        strongSelf.loadedOnce = YES;
        [strongSelf.webView loadHTMLString:html baseURL:nil];
    }];
}

#pragma mark - 更多

- (void)moreTapped {
    UIActionSheet *sheet = [[UIActionSheet alloc] init];
    sheet.delegate = self;
    [sheet addButtonWithTitle:@"刷新"];
    if (self.isMine) {
        [sheet addButtonWithTitle:@"删除"];
        sheet.destructiveButtonIndex = sheet.numberOfButtons - 1;
    } else {
        [sheet addButtonWithTitle:@"举报"];
        sheet.destructiveButtonIndex = sheet.numberOfButtons - 1;
    }
    [sheet addButtonWithTitle:@"取消"];
    sheet.cancelButtonIndex = sheet.numberOfButtons - 1;
    [sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == actionSheet.cancelButtonIndex) return;
    NSString *title = [actionSheet buttonTitleAtIndex:buttonIndex];
    if ([title isEqualToString:@"刷新"]) {
        if (self.loadedOnce) {
            [self.webView reload];
        } else {
            [self loadApp];
        }
    } else if ([title isEqualToString:@"举报"]) {
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"举报小程序"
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
    BOOL isReport = alertView.alertViewStyle == UIAlertViewStylePlainTextInput;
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
        __weak ZCMiniAppRunnerViewController *weakSelf = self;
        [service deleteMiniAppWithID:appID completion:^(NSError *error) {
            ZCMiniAppRunnerViewController *strongSelf = weakSelf;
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
