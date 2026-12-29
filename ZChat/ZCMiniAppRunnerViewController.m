#import "ZCMiniAppRunnerViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCLegacyTextInputAlertView.h"
#import "ZCJuboShareViewController.h"
#import "ZCJSON.h"
#import "ZCHTTPClient.h"

static NSInteger const ZCRunnerAlertTagReport = 9601;
static NSInteger const ZCRunnerAlertTagDelete = 9602;
static NSInteger const ZCRunnerAlertTagAuth = 9603;
static NSString * const ZCRunnerBridgeScheme = @"zchatbridge";

@interface ZCMiniAppRunnerViewController () <UIWebViewDelegate, UIActionSheetDelegate, UIAlertViewDelegate>
@property (nonatomic, copy) NSDictionary *appInfo;
@property (nonatomic, assign) BOOL isMine;
@property (nonatomic, strong) UIWebView *webView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) BOOL loadedOnce;
@property (nonatomic, assign) BOOL fetchedViaMbedTLS;
@property (nonatomic, assign) BOOL loadingApp;
@property (nonatomic, assign) BOOL isFav;
@property (nonatomic, strong) NSMutableArray *sharedQueue;
@property (nonatomic, assign) BOOL sharedBusy;
@property (nonatomic, assign) NSInteger sharedJobGeneration;
@property (nonatomic, copy) NSString *pendingAuthReqID;
@property (nonatomic, assign) BOOL otherAlertVisible;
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
    self.webView.scalesPageToFit = NO;
    self.sharedQueue = [NSMutableArray array];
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

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.webView.delegate = self;
}

- (void)dealloc {
    self.webView.delegate = nil;
    [self.webView stopLoading];
}

#pragma mark - 加载

- (void)loadApp {
    if (self.loadingApp) {
        return;
    }
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service || rid.length == 0) {
        ZCShowAlert(@"无法打开", @"小程序数据不完整");
        return;
    }
    // 与官方网页端一致：外层宿主页 + 内层 iframe 加载 miniapp.php。
    // 小程序内的 window.zchat 桥依赖 window.parent !== window 的 postMessage 通道。
    [self.spinner startAnimating];
    [service touchMiniAppWithRID:rid];
    NSString *escapedRID = [rid stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding] ?: @"";
    NSString *frameURLString = [NSString stringWithFormat:@"https://zchat.appdoge.cn/miniapp.php?rid=%@", escapedRID];
    NSURL *frameURL = [NSURL URLWithString:frameURLString];
    NSURLRequest *probe = frameURL ? [NSURLRequest requestWithURL:frameURL] : nil;
    if (probe && [ZCHTTPClient shouldUseMbedTLSForRequest:probe]) {
        // 小程序页面请求体/响应体较大：策略要求 MbedTLS 时由客户端拉取 HTML，
        // 再注入宿主页 iframe，避免 UIWebView 直接走系统 TLS。
        self.fetchedViaMbedTLS = YES;
        self.loadingApp = YES;
        [self loadAppFrameViaTransport:frameURLString];
        return;
    }
    self.fetchedViaMbedTLS = NO;
    self.loadedOnce = YES;
    NSString *html = [NSString stringWithFormat:
        @"<!DOCTYPE html><html><head><meta charset=\"utf-8\">"
        "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0, minimum-scale=1.0, maximum-scale=1.0, user-scalable=no\">"
        "<style>html,body{margin:0;padding:0;width:100%%;height:100%%;background:#fff;overflow:hidden;}"
        "#zcmini{position:fixed;left:0;top:0;width:100%%;height:100%%;border:0;display:block;background:#fff;}</style>"
        "</head><body><iframe id=\"zcmini\" src=\"%@\"></iframe><script>"
        "(function(){var q=[],sending=false,timer=null,boxes={},seq=0;"
        "function drain(){if(sending||!q.length)return;sending=true;var id=q.shift();"
        "window.location.href='zchatbridge://msg?id='+encodeURIComponent(id);"
        "timer=setTimeout(function(){sending=false;drain();},1500);}"
        "window.__zcTake=function(id){var r=boxes[id];delete boxes[id];if(timer){clearTimeout(timer);timer=null;}sending=false;setTimeout(drain,0);return r||'';};"
        "window.__zcReply=function(s){var f=document.getElementById('zcmini');if(f&&f.contentWindow){try{f.contentWindow.postMessage(s,'*');}catch(e){}}};"
        "function onMsg(ev){var f=document.getElementById('zcmini');if(!f||ev.source!==f.contentWindow)return;"
        "if(typeof ev.data!=='string')return;seq+=1;var id='m'+seq;boxes[id]=ev.data;q.push(id);drain();}"
        "if(window.addEventListener)window.addEventListener('message',onMsg,false);"
        "else if(window.attachEvent)window.attachEvent('onmessage',onMsg);})();"
        "</script></body></html>", frameURLString];
    [self.webView loadHTMLString:html baseURL:[NSURL URLWithString:@"https://zchat.appdoge.cn/"]];
}

- (void)loadAppFrameViaTransport:(NSString *)urlString {
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    NSDictionary *headers = @{@"Accept": @"text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"};
    [[ZCHTTPClient sharedClient] GET:urlString headers:headers completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        void (^finish)(void) = ^{
            ZCMiniAppRunnerViewController *strongSelf = [weakSelf object];
            if (!strongSelf) return;
            strongSelf.loadingApp = NO;
            if (error || data.length == 0 || (response && response.statusCode >= 400)) {
                [strongSelf.spinner stopAnimating];
                strongSelf.loadedOnce = NO;
                ZCShowAlert(@"打开失败", error.localizedDescription ?: @"小程序页面加载失败");
                return;
            }
            NSString *html = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (html.length == 0) {
                html = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
            }
            if (html.length == 0) {
                [strongSelf.spinner stopAnimating];
                strongSelf.loadedOnce = NO;
                ZCShowAlert(@"打开失败", @"小程序页面内容无效");
                return;
            }
            strongSelf.loadedOnce = YES;
            NSString *outer = [strongSelf outerHostHTMLWithFetchedHTML:html];
            [strongSelf.webView loadHTMLString:outer baseURL:[NSURL URLWithString:@"https://zchat.appdoge.cn/"]];
        };
        if ([NSThread isMainThread]) finish(); else dispatch_async(dispatch_get_main_queue(), finish);
    }];
}

- (NSString *)htmlByInjectingBaseURL:(NSString *)html {
    NSString *baseTag = @"<base href=\"https://zchat.appdoge.cn/\">";
    if ([html rangeOfString:@"<base" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        return html;
    }
    NSRange headRange = [html rangeOfString:@"<head" options:NSCaseInsensitiveSearch];
    if (headRange.location != NSNotFound) {
        NSRange gt = [html rangeOfString:@">" options:0 range:NSMakeRange(headRange.location, html.length - headRange.location)];
        if (gt.location != NSNotFound) {
            NSUInteger insertIndex = NSMaxRange(gt);
            return [NSString stringWithFormat:@"%@%@%@",
                    [html substringToIndex:insertIndex], baseTag, [html substringFromIndex:insertIndex]];
        }
    }
    return [baseTag stringByAppendingString:html];
}

- (NSString *)outerHostHTMLWithFetchedHTML:(NSString *)html {
    NSString *withBase = [self htmlByInjectingBaseURL:html ?: @""];
    NSData *data = [withBase dataUsingEncoding:NSUTF8StringEncoding];
    NSString *encoded = ZCBase64Encode(data ?: [NSData data]);
    NSString *template =
        @"<!DOCTYPE html><html><head><meta charset=\"utf-8\">"
        "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0, minimum-scale=1.0, maximum-scale=1.0, user-scalable=no\">"
        "<style>html,body{margin:0;padding:0;width:100%;height:100%;background:#fff;overflow:hidden;}"
        "#zcmini{position:fixed;left:0;top:0;width:100%;height:100%;border:0;display:block;background:#fff;}</style>"
        "</head><body><iframe id=\"zcmini\"></iframe><script>"
        "(function(){var q=[],sending=false,timer=null,boxes={},seq=0;"
        "function drain(){if(sending||!q.length)return;sending=true;var id=q.shift();"
        "window.location.href='zchatbridge://msg?id='+encodeURIComponent(id);"
        "timer=setTimeout(function(){sending=false;drain();},1500);}"
        "window.__zcTake=function(id){var r=boxes[id];delete boxes[id];if(timer){clearTimeout(timer);timer=null;}sending=false;setTimeout(drain,0);return r||'';};"
        "window.__zcReply=function(s){var f=document.getElementById('zcmini');if(f&&f.contentWindow){try{f.contentWindow.postMessage(s,'*');}catch(e){}}};"
        "function onMsg(ev){var f=document.getElementById('zcmini');if(!f||ev.source!==f.contentWindow)return;"
        "if(typeof ev.data!=='string')return;seq+=1;var id='m'+seq;boxes[id]=ev.data;q.push(id);drain();}"
        "if(window.addEventListener)window.addEventListener('message',onMsg,false);"
        "else if(window.attachEvent)window.attachEvent('onmessage',onMsg);"
        "var f=document.getElementById('zcmini');"
        "var bin=atob('__ZC_FETCHED_B64__');"
        "var html=decodeURIComponent(escape(bin));"
        "var d=f.contentDocument||f.contentWindow.document;"
        "d.open();d.write(html);d.close();})();"
        "</script></body></html>";
    return [template stringByReplacingOccurrencesOfString:@"__ZC_FETCHED_B64__" withString:encoded ?: @""];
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
        if (self.loadedOnce && !self.fetchedViaMbedTLS) {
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
        self.otherAlertVisible = YES;
        UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"举报小程序"
                                                        message:@"可填写举报理由（选填）"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                              otherButtonTitles:@"提交", nil];
        alert.alertViewStyle = UIAlertViewStylePlainTextInput;
        alert.tag = ZCRunnerAlertTagReport;
        [alert show];
    } else if ([title isEqualToString:@"删除"]) {
        self.otherAlertVisible = YES;
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"删除这个小程序？"
                                                        message:@"删除后无法恢复"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                              otherButtonTitles:@"删除", nil];
        alert.tag = ZCRunnerAlertTagDelete;
        [alert show];
    }
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    NSInteger tag = alertView.tag;
    if (tag == ZCRunnerAlertTagReport || tag == ZCRunnerAlertTagDelete) {
        self.otherAlertVisible = NO;
    }
    if (tag == ZCRunnerAlertTagAuth) {
        NSString *reqID = self.pendingAuthReqID;
        self.pendingAuthReqID = nil;
        BOOL allow = (buttonIndex != alertView.cancelButtonIndex);
        if (!allow || reqID.length == 0) {
            if (reqID.length > 0) [self replyToReqID:reqID result:@{@"allowed": @NO}];
            return;
        }
        id<ZCChatService> service = [ZCChatClient sharedClient].service;
        NSString *username = service.currentUsername ?: @"";
        NSString *avatar = service.currentUserAvatar ?: @"";
        if (avatar.length > 0 && ![avatar hasPrefix:@"http://"] && ![avatar hasPrefix:@"https://"]) {
            avatar = [avatar hasPrefix:@"/"] ? [@"https://zchat.appdoge.cn" stringByAppendingString:avatar] :
                [@"https://zchat.appdoge.cn/" stringByAppendingString:avatar];
        }
        [self replyToReqID:reqID result:@{@"allowed": @YES, @"username": username, @"avatar": avatar ?: @""}];
        return;
    }
    if (buttonIndex == alertView.cancelButtonIndex) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    if (tag == ZCRunnerAlertTagReport) {
        NSString *reason = [[alertView textFieldAtIndex:0] text];
        [ZCHUD showWithText:@"提交中…"];
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        [service reportMiniAppWithRID:rid reason:reason completion:^(NSError *error) {
            ZCMiniAppRunnerViewController *strongSelf = [weakSelf object];
            if (error) {
                [ZCHUD hide];
                ZCShowAlert(@"举报失败", error.localizedDescription ?: @"请稍后重试");
                return;
            }
            [ZCHUD showToastWithText:@"举报已提交"];
            (void)strongSelf;
        }];
    } else if (tag == ZCRunnerAlertTagDelete) {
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

#pragma mark - 小程序官方桥（getUserInfo / shared storage）

- (NSString *)escapeJSStringLiteralContent:(NSString *)value {
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < value.length; i++) {
        unichar ch = [value characterAtIndex:i];
        if (ch == '\\' || ch == '"') {
            [out appendFormat:@"\\%C", ch];
        } else if (ch == '\n') {
            [out appendString:@"\\n"];
        } else if (ch == '\r') {
            [out appendString:@"\\r"];
        } else if (ch == 0x2028 || ch == 0x2029 || ch < 0x20) {
            [out appendFormat:@"\\u%04x", (unsigned int)ch];
        } else {
            [out appendFormat:@"%C", ch];
        }
    }
    return out;
}

- (void)replyToReqID:(NSString *)reqID result:(NSDictionary *)result {
    if (reqID.length == 0 || !self.webView) return;
    NSDictionary *payload = @{@"__zchat_miniapp_res": @YES, @"reqId": reqID, @"result": result ?: @{}};
    NSData *jsonData = ZCJSONSerializeObject(payload);
    NSString *json = jsonData ? [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding] : nil;
    if (json.length == 0) return;
    NSString *escaped = [self escapeJSStringLiteralContent:json];
    NSString *script = [NSString stringWithFormat:@"window.__zcReply && window.__zcReply(\"%@\");", escaped];
    [self.webView stringByEvaluatingJavaScriptFromString:script];
}

- (void)handleBridgePayloadString:(NSString *)raw {
    if (![raw isKindOfClass:[NSString class]] || raw.length == 0) return;
    id parsed = ZCJSONParseData([raw dataUsingEncoding:NSUTF8StringEncoding]);
    if (![parsed isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *m = (NSDictionary *)parsed;
    if (![[m objectForKey:@"__zchat_miniapp"] isKindOfClass:[NSNumber class]] ||
        ![[m objectForKey:@"__zchat_miniapp"] boolValue]) return;
    NSString *expectedRID = ZCStringValue(self.appInfo[@"rid"]);
    NSString *rid = ZCStringValue(m[@"rid"]);
    if (expectedRID.length == 0 || ![rid isEqualToString:expectedRID]) return;
    NSString *type = ZCStringValue(m[@"type"]);
    NSString *reqID = ZCStringValue(m[@"reqId"]);

    if ([type isEqualToString:@"getUserInfo"]) {
        if (reqID.length == 0) return;
        if (self.otherAlertVisible) {
            [self replyToReqID:reqID result:@{@"allowed": @NO}];
            return;
        }
        if (self.pendingAuthReqID.length > 0) {
            [self replyToReqID:self.pendingAuthReqID result:@{@"allowed": @NO}];
            self.pendingAuthReqID = nil;
        }
        self.pendingAuthReqID = reqID;
        NSString *name = ZCStringValue(self.appInfo[@"name"]);
        if (name.length == 0) name = @"小程序";
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"权限申请"
                                                        message:[NSString stringWithFormat:@"%@ 申请获取你的用户名和头像，是否允许？", name]
                                                       delegate:self
                                              cancelButtonTitle:@"拒绝"
                                              otherButtonTitles:@"允许", nil];
        alert.tag = ZCRunnerAlertTagAuth;
        [alert show];
        return;
    }

    if ([type isEqualToString:@"shared_get"]) {
        if (reqID.length == 0) return;
        [self.sharedQueue addObject:@{@"op": @"get", @"reqId": reqID}];
        [self processNextSharedJob];
    } else if ([type isEqualToString:@"shared_set"] || [type isEqualToString:@"shared_remove"]) {
        if (reqID.length == 0) return;
        BOOL isSet = [type isEqualToString:@"shared_set"];
        NSString *key = ZCStringValue(m[@"key"]);
        NSString *value = m[@"value"] == nil || [m[@"value"] isKindOfClass:[NSNull class]] ? @"" : ZCStringValue(m[@"value"]);
        [self.sharedQueue addObject:@{@"op": isSet ? @"set" : @"remove", @"key": key ?: @"", @"value": value ?: @"", @"reqId": reqID}];
        [self processNextSharedJob];
    } else if ([type isEqualToString:@"shared_patch"]) {
        NSDictionary *sset = [m[@"set"] isKindOfClass:[NSDictionary class]] ? m[@"set"] : @{};
        NSDictionary *sdelMap = [m[@"del"] isKindOfClass:[NSDictionary class]] ? m[@"del"] : @{};
        NSMutableArray *sdel = [NSMutableArray array];
        for (id k in [sdelMap allKeys]) {
            if ([k isKindOfClass:[NSString class]]) [sdel addObject:k];
        }
        NSData *setData = ZCJSONSerializeObject(sset);
        NSData *delData = ZCJSONSerializeObject(sdel);
        NSString *setJSON = setData ? [[NSString alloc] initWithData:setData encoding:NSUTF8StringEncoding] : @"{}";
        NSString *delJSON = delData ? [[NSString alloc] initWithData:delData encoding:NSUTF8StringEncoding] : @"[]";
        [self.sharedQueue addObject:@{@"op": @"patch", @"setJSON": setJSON ?: @"{}", @"removeJSON": delJSON ?: @"[]", @"reqId": @""}];
        [self processNextSharedJob];
    }
}

- (void)processNextSharedJob {
    if (self.sharedBusy || self.sharedQueue.count == 0) return;
    NSDictionary *job = self.sharedQueue[0];
    [self.sharedQueue removeObjectAtIndex:0];
    self.sharedBusy = YES;
    self.sharedJobGeneration += 1;
    NSInteger generation = self.sharedJobGeneration;
    NSString *op = job[@"op"];
    NSString *reqID = ZCStringValue(job[@"reqId"]);
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    void (^done)(NSDictionary *, NSError *) = ^(NSDictionary *data, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ZCMiniAppRunnerViewController *strongSelf = [weakSelf object];
            if (!strongSelf || !strongSelf.sharedBusy || strongSelf.sharedJobGeneration != generation) return;
            strongSelf.sharedBusy = NO;
            if (reqID.length > 0) {
                NSDictionary *result = error ?
                    @{@"success": @NO, @"msg": error.localizedDescription ?: @"保存失败"} :
                    @{@"success": @YES, @"data": data ?: @{}};
                [strongSelf replyToReqID:reqID result:result];
            }
            [strongSelf processNextSharedJob];
        });
    };
    // 共享存储串行队列原本没有看门狗：一个请求挂住会卡死后续所有读写。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ZCMiniAppRunnerViewController *strongSelf = [weakSelf object];
        if (!strongSelf || !strongSelf.sharedBusy || strongSelf.sharedJobGeneration != generation) return;
        strongSelf.sharedJobGeneration += 1;
        strongSelf.sharedBusy = NO;
        if (reqID.length > 0) {
            [strongSelf replyToReqID:reqID result:@{@"success": @NO, @"msg": @"存储请求超时，请重试"}];
        }
        [strongSelf processNextSharedJob];
    });
    if (!service) {
        done(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if ([op isEqualToString:@"get"]) {
        [service miniAppSharedGetWithRID:rid completion:done];
    } else if ([op isEqualToString:@"set"] || [op isEqualToString:@"remove"]) {
        [service miniAppSharedWithRID:rid op:op key:job[@"key"] value:job[@"value"] setJSON:nil removeJSON:nil completion:done];
    } else {
        [service miniAppSharedWithRID:rid op:@"patch" key:nil value:nil setJSON:job[@"setJSON"] removeJSON:job[@"removeJSON"] completion:done];
    }
}

#pragma mark - UIWebViewDelegate

- (BOOL)webView:(UIWebView *)webView shouldStartLoadWithRequest:(NSURLRequest *)request navigationType:(UIWebViewNavigationType)navigationType {
    NSURL *url = request.URL;
    if ([url.scheme.lowercaseString isEqualToString:ZCRunnerBridgeScheme]) {
        NSString *query = url.query ?: @"";
        NSString *reqToken = nil;
        for (NSString *part in [query componentsSeparatedByString:@"&"]) {
            if ([part hasPrefix:@"id="]) {
                reqToken = [[part substringFromIndex:3] stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
            }
        }
        if (reqToken.length > 0) {
            // 不在 shouldStartLoad 内同步执行 JS：先取消这次 URL 导航，下一主循环再取回消息，
            // 避免 UIWebView 在 WebKit 导航回调中重入 JavaScript 造成卡死或桥丢包。
            ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
            dispatch_async(dispatch_get_main_queue(), ^{
                ZCMiniAppRunnerViewController *strongSelf = [weakSelf object];
                UIWebView *currentWebView = strongSelf.webView;
                if (!strongSelf || !currentWebView) return;
                NSString *safeToken = [strongSelf escapeJSStringLiteralContent:reqToken];
                NSString *script = [NSString stringWithFormat:@"window.__zcTake ? window.__zcTake(\"%@\") : ''", safeToken];
                NSString *raw = [currentWebView stringByEvaluatingJavaScriptFromString:script];
                [strongSelf handleBridgePayloadString:raw];
            });
        }
        return NO;
    }
    return YES;
}

- (void)webViewDidFinishLoad:(UIWebView *)webView {
    [self.spinner stopAnimating];
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error {
    [self.spinner stopAnimating];
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) {
        return;
    }
}

@end
