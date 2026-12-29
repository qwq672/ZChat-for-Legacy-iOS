#import "ZCHTTPClient.h"
#import "ZCChatService.h"
#import "ZCSecurity.h"
#import "ZCUtil.h"
#import "ZCMbedTLSHTTPTransport.h"
#import "ZCTransportLog.h"
#import <Security/Security.h>

// 老设备（如 256MB RAM 的 iPhone 3GS / iPod touch 4）防单次响应无限缓冲导致 OOM 闪退。
static const NSUInteger kZCHTTPMaxBufferedBytes = 32 * 1024 * 1024;
// 请求体超过该阈值视为大请求，在“仅大文件/图片上传使用 MbedTLS”模式下改走 MbedTLS。
static const NSUInteger kZCHTTPLargeUploadBodyThreshold = 32 * 1024;
static NSString * const kZCSSLModeDefaultsKey = @"zchat.network.sslMode";

NSString * const ZCSSLModeDidChangeNotification = @"ZCNetworkSSLSettingsDidChange";

ZCSSLMode ZCGetSSLMode(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:kZCSSLModeDefaultsKey] == nil) {
        return ZCSSLModeLargeUploadMbedTLS;
    }
    NSInteger value = [defaults integerForKey:kZCSSLModeDefaultsKey];
    if (value < ZCSSLModeSystemNative || value > ZCSSLModeLargeUploadMbedTLS) {
        return ZCSSLModeLargeUploadMbedTLS;
    }
    return (ZCSSLMode)value;
}

void ZCSetSSLMode(ZCSSLMode mode) {
    if (mode < ZCSSLModeSystemNative || mode > ZCSSLModeLargeUploadMbedTLS) {
        mode = ZCSSLModeLargeUploadMbedTLS;
    }
    if (ZCGetSSLMode() == mode && [[NSUserDefaults standardUserDefaults] objectForKey:kZCSSLModeDefaultsKey] != nil) {
        return;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setInteger:(NSInteger)mode forKey:kZCSSLModeDefaultsKey];
    [defaults synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCSSLModeDidChangeNotification object:nil];
}

NSString *ZCSSLModeTitle(ZCSSLMode mode) {
    switch (mode) {
        case ZCSSLModeSystemNative:
            return @"使用系统原生";
        case ZCSSLModeMbedTLS:
            return @"使用 MbedTLS";
        case ZCSSLModeAuto:
            return @"自动";
        case ZCSSLModeLargeUploadMbedTLS:
            return @"仅大文件/图片上传使用 MbedTLS";
    }
    return @"自动";
}

NSString *ZCSSLModeShortTitle(ZCSSLMode mode) {
    switch (mode) {
        case ZCSSLModeSystemNative:
            return @"系统原生";
        case ZCSSLModeMbedTLS:
            return @"MbedTLS";
        case ZCSSLModeAuto:
            return @"自动";
        case ZCSSLModeLargeUploadMbedTLS:
            return @"大文件 MbedTLS";
    }
    return @"自动";
}

// iOS 7 以下系统 TLS 栈（SecureTransport）过旧：直接用 mbedTLS 传输。
// iOS 7+ 默认走系统栈，但一旦遇到 SSL/TLS 相关错误则自动回落 mbedTLS
// （mbedTLS 使用内置的最新根证书，不受系统根证书过期影响）。
static BOOL ZCShouldUseMbedTLSPrimary(void) {
    return [[[UIDevice currentDevice] systemVersion] compare:@"7.0" options:NSNumericSearch] == NSOrderedAscending;
}

static BOOL ZCRequestUsesHTTPS(NSURLRequest *request) {
    return [[[request.URL scheme] lowercaseString] isEqualToString:@"https"];
}

static NSString *ZCHTTPActionFromRequest(NSURLRequest *request) {
    NSData *body = request.HTTPBody;
    if (body.length == 0 || body.length > 256 * 1024) {
        return nil;
    }
    NSString *bodyString = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
    if (bodyString.length == 0) {
        return nil;
    }
    NSRange actionRange = [bodyString rangeOfString:@"action="];
    if (actionRange.location != NSNotFound) {
        NSUInteger start = NSMaxRange(actionRange);
        NSRange amp = [bodyString rangeOfString:@"&" options:0 range:NSMakeRange(start, bodyString.length - start)];
        NSUInteger end = amp.location == NSNotFound ? bodyString.length : amp.location;
        return [bodyString substringWithRange:NSMakeRange(start, end - start)];
    }
    NSRange nameRange = [bodyString rangeOfString:@"name=\"action\""];
    if (nameRange.location == NSNotFound) {
        return nil;
    }
    NSRange valueStart = [bodyString rangeOfString:@"\r\n\r\n"
                                          options:0
                                            range:NSMakeRange(NSMaxRange(nameRange), bodyString.length - NSMaxRange(nameRange))];
    if (valueStart.location == NSNotFound) {
        return nil;
    }
    NSUInteger start = NSMaxRange(valueStart);
    NSRange endRange = [bodyString rangeOfString:@"\r\n" options:0 range:NSMakeRange(start, bodyString.length - start)];
    if (endRange.location == NSNotFound) {
        return nil;
    }
    return [bodyString substringWithRange:NSMakeRange(start, endRange.location - start)];
}

static BOOL ZCActionNeedsLargeUploadTransport(NSString *action) {
    static NSSet *actions = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        actions = [NSSet setWithObjects:
            @"upload_private_image", @"upload_group_image",
            @"upload_private_voice", @"upload_group_voice",
            @"upload_avatar", @"upload_group_avatar",
            @"jubo_post", @"jubo_upload_image",
            @"miniapp_detail", @"miniapp_publish", @"miniapp_update", @"miniapp_logo",
            nil];
    });
    return action.length > 0 && [actions containsObject:action];
}

static BOOL ZCRequestLooksLikeLargeUpload(NSURLRequest *request) {
    if (!request.URL) {
        return NO;
    }
    NSString *path = [request.URL.path lowercaseString] ?: @"";
    if ([path rangeOfString:@"miniapp.php"].location != NSNotFound ||
        [path rangeOfString:@"/miniapp/"].location != NSNotFound) {
        return YES;
    }
    NSString *method = request.HTTPMethod.length > 0 ? [request.HTTPMethod uppercaseString] : @"GET";
    if ([method isEqualToString:@"GET"] || [method isEqualToString:@"HEAD"]) {
        return NO;
    }
    NSData *body = request.HTTPBody;
    if (body.length >= kZCHTTPLargeUploadBodyThreshold) {
        return YES;
    }
    NSString *contentType = [[request valueForHTTPHeaderField:@"Content-Type"] lowercaseString] ?: @"";
    if ([contentType rangeOfString:@"multipart/form-data"].location != NSNotFound) {
        return YES;
    }
    NSString *action = ZCHTTPActionFromRequest(request);
    return ZCActionNeedsLargeUploadTransport(action);
}

static BOOL ZCMbedTLSAllowedForRequest(NSURLRequest *request) {
    return request != nil && [ZCMbedTLSHTTPTransport isAvailable] && ZCRequestUsesHTTPS(request);
}

static BOOL ZCShouldAllowMbedTLSFallback(NSURLRequest *request) {
    if (!ZCMbedTLSAllowedForRequest(request)) {
        return NO;
    }
    ZCSSLMode mode = ZCGetSSLMode();
    if (mode == ZCSSLModeSystemNative || mode == ZCSSLModeMbedTLS) {
        return NO;
    }
    return YES;
}

static BOOL ZCIsSSLRelatedError(NSError *error) {
    if (!error) {
        return NO;
    }
    if ([error.domain isEqualToString:ZCChatServiceErrorDomain] && error.code == ZCChatServiceErrorCert) {
        return YES;
    }
    if ([error.domain isEqualToString:NSURLErrorDomain]) {
        switch (error.code) {
            case NSURLErrorSecureConnectionFailed:
            case NSURLErrorServerCertificateHasBadDate:
            case NSURLErrorServerCertificateUntrusted:
            case NSURLErrorServerCertificateHasUnknownRoot:
            case NSURLErrorServerCertificateNotYetValid:
            case NSURLErrorClientCertificateRejected:
            case NSURLErrorClientCertificateRequired:
                return YES;
            default:
                return NO;
        }
    }
    return NO;
}

// 与 ZCMbedTLSHTTPTransport.m 中的错误码保持一致（该域未导出到头文件）。
static NSError *ZCNormalizeMbedTLSError(NSError *error) {
    if (!error || ![error.domain isEqualToString:@"ZCMbedTLSErrorDomain"]) {
        return error;
    }
    NSString *message = error.localizedDescription.length > 0 ? error.localizedDescription : @"网络请求失败";
    switch (error.code) {
        case -6: // 证书校验失败：单独分类，不按普通断网反复重试
            return ZCMakeError(ZCChatServiceErrorCert, message);
        case -9: // 响应超过大小上限
        case -10: // 无效 URL
            return ZCMakeError(ZCChatServiceErrorProtocol, message);
        case -1: // 传输不可用
        case -2: // DNS
        case -3: // connect
        case -4: // timeout
        case -5: // TLS handshake（对端重置/弱网中断也常见，按网络错误重试）
        case -7: // IO
        case -8: // 响应头/响应体不完整，常见于弱网连接中途断开
        default:
            return ZCMakeError(ZCChatServiceErrorNetwork, message);
    }
}

@interface ZCHTTPOperation : NSObject <NSURLConnectionDelegate>
@property (nonatomic, strong) NSURLRequest *request;
@property (nonatomic, strong) NSURLConnection *connection;
@property (nonatomic, strong) NSMutableData *buffer;
@property (nonatomic, strong) NSHTTPURLResponse *response;
@property (nonatomic, copy) ZCHTTPCompletion completion;
@property (nonatomic, assign) id owner;
@property (nonatomic, assign) BOOL certFailed;
@property (nonatomic, assign) BOOL finished;
- (instancetype)initWithRequest:(NSURLRequest *)request;
- (void)start;
@end

@implementation ZCHTTPOperation

- (instancetype)initWithRequest:(NSURLRequest *)request {
    self = [super init];
    if (self) {
        _request = request;
        _buffer = [NSMutableData data];
    }
    return self;
}

- (void)start {
    NSMutableURLRequest *mutableRequest = [self.request mutableCopy];
    NSUInteger bodyLength = self.request.HTTPBody.length;
    NSString *contentType = [[self.request valueForHTTPHeaderField:@"Content-Type"] lowercaseString] ?: @"";
    BOOL largeUpload = bodyLength >= kZCHTTPLargeUploadBodyThreshold ||
                       [contentType rangeOfString:@"multipart/form-data"].location != NSNotFound;
    // 系统原生 NSURLConnection 的 timeoutInterval 是整次请求总超时；大文件上传在旧设备/弱网下
    // 45 秒很容易不够，放宽到 180 秒，避免大请求被总超时直接掐断。
    [mutableRequest setTimeoutInterval:(largeUpload ? 180.0 : 45.0)];
    [mutableRequest setCachePolicy:NSURLRequestReloadIgnoringLocalCacheData];
    self.request = mutableRequest;
    self.connection = [[NSURLConnection alloc] initWithRequest:mutableRequest delegate:self startImmediately:NO];
    [self.connection scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [self.connection start];
}

- (void)finishWithError:(NSError *)error {
    if (self.finished) {
        return;
    }
    self.finished = YES;
    self.connection = nil;
    id owner = self.owner;
    self.owner = nil;
    ZCHTTPCompletion completion = self.completion;
    self.completion = nil;
    NSData *resultData = error ? nil : [self.buffer copy];
    NSHTTPURLResponse *resultResponse = self.response;
    // Keep the operation retained in the client's set until the completion
    // has finished running, so `self` cannot be deallocated mid-method.
    if (completion) {
        completion(resultData, resultResponse, error);
    }
    if ([owner respondsToSelector:@selector(operationDidFinish:)]) {
        [owner performSelector:@selector(operationDidFinish:) withObject:self];
    }
}

- (void)connection:(NSURLConnection *)connection willSendRequestForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    NSString *method = challenge.protectionSpace.authenticationMethod;
    if ([method isEqualToString:NSURLAuthenticationMethodServerTrust]) {
        SecTrustRef trust = challenge.protectionSpace.serverTrust;
        if (ZCEvaluateServerTrust(trust, challenge.protectionSpace.host)) {
            NSURLCredential *credential = [NSURLCredential credentialForTrust:trust];
            [challenge.sender useCredential:credential forAuthenticationChallenge:challenge];
        } else {
            self.certFailed = YES;
            [challenge.sender cancelAuthenticationChallenge:challenge];
        }
    } else {
        [challenge.sender performDefaultHandlingForAuthenticationChallenge:challenge];
    }
}

- (NSURLRequest *)connection:(NSURLConnection *)connection willSendRequest:(NSURLRequest *)request redirectResponse:(NSURLResponse *)redirectResponse {
    return request;
}


- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
    if (self.finished) {
        return;
    }
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        self.response = (NSHTTPURLResponse *)response;
    }
    [self.buffer setLength:0];
    long long expectedLength = [response expectedContentLength];
    if (expectedLength > 0 && (unsigned long long)expectedLength > kZCHTTPMaxBufferedBytes) {
        [connection cancel];
        self.connection = nil;
        [self finishWithError:ZCMakeError(ZCChatServiceErrorNetwork, @"响应数据过大")];
    }
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
    if (self.finished) {
        return;
    }
    if (self.buffer.length + data.length > kZCHTTPMaxBufferedBytes) {
        [connection cancel];
        self.connection = nil;
        [self finishWithError:ZCMakeError(ZCChatServiceErrorNetwork, @"响应数据过大")];
        return;
    }
    [self.buffer appendData:data];
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
    [self finishWithError:nil];
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
    if (self.certFailed) {
        [self finishWithError:ZCMakeError(ZCChatServiceErrorCert, @"服务器证书校验失败")];
        return;
    }
    [self finishWithError:[ZCHTTPClient networkErrorFromError:error]];
}

@end

@interface ZCHTTPClient ()
@property (nonatomic, strong) NSMutableSet *operations;
@end

@implementation ZCHTTPClient

+ (instancetype)sharedClient {
    static ZCHTTPClient *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ZCHTTPClient alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _operations = [NSMutableSet set];
    }
    return self;
}

- (void)operationDidFinish:(ZCHTTPOperation *)operation {
    [self.operations removeObject:operation];
}

- (NSMutableURLRequest *)baseRequestWithURL:(NSString *)urlString headers:(NSDictionary *)headers {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setHTTPShouldHandleCookies:YES];
    [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 6_1_6 like Mac OS X) AppleWebKit/536.26 (KHTML, like Gecko) Version/6.0 Mobile/10B329 Safari/8536.25" forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"zh-CN,zh;q=0.9,en;q=0.5" forHTTPHeaderField:@"Accept-Language"];
    for (NSString *key in headers) {
        id value = headers[key];
        if (key && [value isKindOfClass:[NSString class]]) {
            [request setValue:value forHTTPHeaderField:key];
        }
    }
    return request;
}

+ (BOOL)shouldUseMbedTLSForRequest:(NSURLRequest *)request {
    if (!ZCMbedTLSAllowedForRequest(request)) {
        return NO;
    }
    ZCSSLMode mode = ZCGetSSLMode();
    switch (mode) {
        case ZCSSLModeSystemNative:
            return NO;
        case ZCSSLModeMbedTLS:
            return YES;
        case ZCSSLModeAuto:
            return ZCShouldUseMbedTLSPrimary();
        case ZCSSLModeLargeUploadMbedTLS:
            return ZCRequestLooksLikeLargeUpload(request);
    }
    return NO;
}

- (void)enqueueRequest:(NSURLRequest *)request completion:(ZCHTTPCompletion)completion {
    if (!request) {
        if (completion) {
            completion(nil, nil, ZCMakeError(ZCChatServiceErrorProtocol, @"无效的请求地址"));
        }
        return;
    }
    if ([ZCHTTPClient shouldUseMbedTLSForRequest:request]) {
        [[ZCMbedTLSHTTPTransport sharedTransport] performRequest:request completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
            if (completion) completion(data, response, ZCNormalizeMbedTLSError(error));
        }];
        return;
    }
    BOOL allowFallback = ZCShouldAllowMbedTLSFallback(request);
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    ZCHTTPCompletion wrappedCompletion = ^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        if (error && allowFallback && ZCIsSSLRelatedError(error)) {
            [[weakSelf object] retryWithMbedTLS:request completion:completion];
            return;
        }
        if (completion) {
            completion(data, response, error);
        }
    };
    ZCHTTPOperation *operation = [[ZCHTTPOperation alloc] initWithRequest:request];
    operation.completion = wrappedCompletion;
    operation.owner = self;
    [self.operations addObject:operation];
    [operation start];
}

- (void)retryWithMbedTLS:(NSURLRequest *)request completion:(ZCHTTPCompletion)completion {
    [ZCTransportLog appendLine:[NSString stringWithFormat:@"系统 TLS 失败，回落 mbedTLS: %@", request.URL.absoluteString ?: @"?"]];
    [[ZCMbedTLSHTTPTransport sharedTransport] performRequest:request completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        if (completion) {
            error = ZCNormalizeMbedTLSError(error);
            if (error && ![error.domain isEqualToString:NSURLErrorDomain] &&
                ![error.domain isEqualToString:ZCChatServiceErrorDomain]) {
                error = [ZCHTTPClient networkErrorFromError:error];
            }
            completion(data, response, error);
        }
    }];
}

- (void)GET:(NSString *)urlString headers:(NSDictionary *)headers completion:(ZCHTTPCompletion)completion {
    NSMutableURLRequest *request = [self baseRequestWithURL:urlString headers:headers];
    [request setHTTPMethod:@"GET"];
    [self enqueueRequest:request completion:completion];
}

- (void)POSTForm:(NSString *)urlString parameters:(NSDictionary *)parameters headers:(NSDictionary *)headers completion:(ZCHTTPCompletion)completion {
    NSMutableURLRequest *request = [self baseRequestWithURL:urlString headers:headers];
    [request setHTTPMethod:@"POST"];
    NSString *bodyString = ZCFormEncodeParameters(parameters ?: @{});
    NSData *body = [bodyString dataUsingEncoding:NSUTF8StringEncoding];
    [request setValue:@"application/x-www-form-urlencoded; charset=UTF-8" forHTTPHeaderField:@"Content-Type"];
    [request setValue:[NSString stringWithFormat:@"%lu", (unsigned long)body.length] forHTTPHeaderField:@"Content-Length"];
    [request setHTTPBody:body];
    [self enqueueRequest:request completion:completion];
}

- (void)POSTMultipart:(NSString *)urlString
           parameters:(NSDictionary *)parameters
            fileField:(NSString *)fileField
             fileName:(NSString *)fileName
             mimeType:(NSString *)mimeType
             fileData:(NSData *)fileData
              headers:(NSDictionary *)headers
           completion:(ZCHTTPCompletion)completion {
    NSString *boundary = [NSString stringWithFormat:@"----ZChatBoundary%u%u", (unsigned int)arc4random(), (unsigned int)arc4random()];
    NSMutableData *body = [NSMutableData data];
    NSArray *keys = [[parameters allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return [a compare:b];
    }];
    for (id key in keys) {
        id value = parameters[key];
        if (value == nil) {
            continue;
        }
        NSString *partHeader = [NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"%@\"\r\n\r\n%@\r\n",
                                boundary, ZCStringValue(key), ZCStringValue(value)];
        [body appendData:[partHeader dataUsingEncoding:NSUTF8StringEncoding]];
    }
    NSString *filePartHeader = [NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"%@\"; filename=\"%@\"\r\nContent-Type: %@\r\n\r\n",
                                boundary,
                                fileField.length > 0 ? fileField : @"file",
                                fileName.length > 0 ? fileName : @"upload.jpg",
                                mimeType.length > 0 ? mimeType : @"application/octet-stream"];
    [body appendData:[filePartHeader dataUsingEncoding:NSUTF8StringEncoding]];
    if (fileData.length > 0) {
        [body appendData:fileData];
    }
    [body appendData:[@"\r\n" dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:[[NSString stringWithFormat:@"--%@--\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];

    NSMutableURLRequest *request = [self baseRequestWithURL:urlString headers:headers];
    [request setHTTPMethod:@"POST"];
    [request setValue:[NSString stringWithFormat:@"multipart/form-data; boundary=%@", boundary] forHTTPHeaderField:@"Content-Type"];
    [request setValue:[NSString stringWithFormat:@"%lu", (unsigned long)body.length] forHTTPHeaderField:@"Content-Length"];
    [request setHTTPBody:body];
    [self enqueueRequest:request completion:completion];
}

+ (NSError *)networkErrorFromError:(NSError *)error {
    if (!error) {
        return ZCMakeError(ZCChatServiceErrorNetwork, @"网络请求失败");
    }
    if ([error.domain isEqualToString:NSURLErrorDomain]) {
        switch (error.code) {
            case NSURLErrorNotConnectedToInternet:
                return ZCMakeError(ZCChatServiceErrorNetwork, @"网络不可用，请检查网络连接");
            case NSURLErrorTimedOut:
                return ZCMakeError(ZCChatServiceErrorNetwork, @"网络请求超时，请稍后重试");
            case NSURLErrorCannotFindHost:
            case NSURLErrorCannotConnectToHost:
            case NSURLErrorDNSLookupFailed:
            case NSURLErrorNetworkConnectionLost:
                return ZCMakeError(ZCChatServiceErrorNetwork, @"无法连接服务器");
            case NSURLErrorServerCertificateUntrusted:
            case NSURLErrorServerCertificateHasBadDate:
            case NSURLErrorServerCertificateNotYetValid:
            case NSURLErrorServerCertificateHasUnknownRoot:
                return ZCMakeError(ZCChatServiceErrorCert, @"服务器证书校验失败");
            case NSURLErrorCancelled:
                return ZCMakeError(ZCChatServiceErrorNetwork, @"网络请求已取消");
            default:
                break;
        }
    }
    NSString *message = error.localizedDescription.length > 0 ? error.localizedDescription : @"网络请求失败";
    return ZCMakeError(ZCChatServiceErrorNetwork, message);
}

@end
