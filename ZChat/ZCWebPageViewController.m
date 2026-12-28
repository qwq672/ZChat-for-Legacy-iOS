#import "ZCWebPageViewController.h"
#import "ZCUI.h"

@interface ZCWebPageViewController () <UIWebViewDelegate>
@property (nonatomic, copy) NSString *pageTitle;
@property (nonatomic, copy) NSString *urlString;
@property (nonatomic, strong) UIWebView *webView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) BOOL pendingInvalidURLAlert;
@end

@implementation ZCWebPageViewController

- (instancetype)initWithTitle:(NSString *)title URLString:(NSString *)urlString {
    self = [super init];
    if (self) {
        _pageTitle = [title copy];
        _urlString = [urlString copy];
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = self.pageTitle.length > 0 ? self.pageTitle : @"网站";
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Safari"
                                                                              style:UIBarButtonItemStyleBordered
                                                                             target:self
                                                                             action:@selector(openInSafari)];

    self.webView = [[UIWebView alloc] initWithFrame:self.view.bounds];
    self.webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.webView.delegate = self;
    self.webView.backgroundColor = ZCSurfaceColor();
    [self.view addSubview:self.webView];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    self.spinner.center = CGPointMake(self.view.bounds.size.width / 2.0, self.view.bounds.size.height / 2.0);
    self.spinner.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin |
                                    UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];

    NSURL *url = [NSURL URLWithString:self.urlString];
    if (url) {
        [self.spinner startAnimating];
        [self.webView loadRequest:[NSURLRequest requestWithURL:url]];
    } else {
        // iOS 8~10 在 push 转场中弹 UIAlertView 会被系统丢弃，延后到页面出现后再提示。
        self.pendingInvalidURLAlert = YES;
    }
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.pendingInvalidURLAlert) {
        self.pendingInvalidURLAlert = NO;
        ZCShowAlert(@"无法打开", @"网站地址无效");
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
}

- (void)dealloc {
    self.webView.delegate = nil;
    [self.webView stopLoading];
}

- (void)openInSafari {
    NSURL *url = [NSURL URLWithString:self.urlString];
    if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
        [[UIApplication sharedApplication] openURL:url];
    }
}

- (void)webViewDidFinishLoad:(UIWebView *)webView {
    [self.spinner stopAnimating];
    if (self.pageTitle.length == 0) {
        NSString *title = [webView stringByEvaluatingJavaScriptFromString:@"document.title"];
        if (title.length > 0) self.title = title;
    }
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error {
    [self.spinner stopAnimating];
    if (error && error.code == -999) return;
    ZCShowAlert(@"加载失败", error.localizedDescription ?: @"网页暂时无法打开");
}

@end
