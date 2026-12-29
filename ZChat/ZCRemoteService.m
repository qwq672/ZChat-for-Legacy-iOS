#import "ZCRemoteService.h"
#import <UIKit/UIKit.h>
#import "ZCUI.h"
#import "ZCStore.h"
#import "ZCUtil.h"
#import "ZCSession.h"
#import "ZCHTTPClient.h"
#import "ZCWebSocket.h"
#import "ZCBootTrace.h"
#import "ZCJuboPost.h"

static NSString * const kZChatBaseURL = @"https://zchat.appdoge.cn/";
static NSString * const kZChatOrigin = @"https://zchat.appdoge.cn";
static NSString * const kZeroIDLoginPage = @"https://zeroid.appdoge.cn/?app=zchat";
static NSString * const kZeroIDLoginAction = @"https://zeroid.appdoge.cn/index.php";
static NSString * const kZeroIDOrigin = @"https://zeroid.appdoge.cn";

static void ZCAddTimerToMainRunLoop(NSTimer *timer) {
    if (timer) {
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    }
}

static NSString *ZCMatchFirst(NSString *string, NSString *pattern) {
    if (string.length == 0 || pattern.length == 0) {
        return nil;
    }
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                           options:NSRegularExpressionCaseInsensitive
                                                                             error:NULL];
    if (!regex) {
        return nil;
    }
    NSTextCheckingResult *match = [regex firstMatchInString:string options:0 range:NSMakeRange(0, string.length)];
    if (!match || match.numberOfRanges < 2) {
        return nil;
    }
    NSString *value = [string substringWithRange:[match rangeAtIndex:1]];
    return value.length > 0 ? value : nil;
}

// 站点 CSRF 早期使用 `var CSRF_TOKEN = "..."`，新版页面改为
// `window.ZC_CSRF = "..."` 或隐藏表单 `<input name="csrf" value="...">`。
// 同时兼容多种写法，避免页面改版后登录/恢复登录误判为「登录已过期」。
static NSString *ZCExtractCSRFToken(NSString *html) {
    if (html.length == 0) {
        return nil;
    }
    NSArray *patterns = @[
        @"var\\s+CSRF_TOKEN\\s*=\\s*\"([^\"]+)\"",
        @"CSRF_TOKEN\\s*=\\s*\"([^\"]+)\"",
        @"window\\.ZC_CSRF\\s*=\\s*\"([^\"]+)\"",
        @"ZC_CSRF\\s*=\\s*\"([^\"]+)\"",
        @"<input[^>]*name=[\"']csrf_token[\"'][^>]*value=[\"']([^\"']+)[\"']",
        @"<input[^>]*name=[\"']csrf[\"'][^>]*value=[\"']([^\"']+)[\"']",
        @"<input[^>]*value=[\"']([^\"']+)[\"'][^>]*name=[\"']csrf[\"']"
    ];
    for (NSString *pattern in patterns) {
        NSString *token = ZCMatchFirst(html, pattern);
        if (token.length > 0) {
            return token;
        }
    }
    return nil;
}

// 登录成功后跳到主站页面才会出现 CSRF_TOKEN / csrf_token；
// ZeroID 登录表单自身的 <input name="csrf"> 在登录失败页同样存在，不能作为成功依据。
static NSString *ZCExtractSiteCSRFToken(NSString *html) {
    if (html.length == 0) {
        return nil;
    }
    NSArray *patterns = @[
        @"var\\s+CSRF_TOKEN\\s*=\\s*\"([^\"]+)\"",
        @"CSRF_TOKEN\\s*=\\s*\"([^\"]+)\"",
        @"window\\.ZC_CSRF\\s*=\\s*\"([^\"]+)\"",
        @"ZC_CSRF\\s*=\\s*\"([^\"]+)\"",
        @"<input[^>]*name=[\"']csrf_token[\"'][^>]*value=[\"']([^\"']+)[\"']"
    ];
    for (NSString *pattern in patterns) {
        NSString *token = ZCMatchFirst(html, pattern);
        if (token.length > 0) {
            return token;
        }
    }
    return nil;
}

// ZeroID 登录失败时通过 window.ZC_FLASH_ERR 下发明确原因（如「账号或密码不正确」）。
static NSString *ZCExtractFlashError(NSString *html) {
    if (html.length == 0) {
        return nil;
    }
    NSString *err = ZCMatchFirst(html, @"window\\.ZC_FLASH_ERR\\s*=\\s*\"([^\"]*)\"");
    if (err.length == 0) {
        err = ZCMatchFirst(html, @"ZC_FLASH_ERR\\s*=\\s*'([^']*)'");
    }
    return err.length > 0 ? err : nil;
}

// 仅对可恢复的网络/服务器抖动重试，认证失败与业务错误不重试。
static BOOL ZCIsTransientError(NSError *error) {
    if (!error) {
        return NO;
    }
    if ([error.domain isEqualToString:ZCChatServiceErrorDomain]) {
        return error.code == ZCChatServiceErrorNetwork || error.code == ZCChatServiceErrorServer;
    }
    return [error.domain isEqualToString:NSURLErrorDomain];
}

static NSDictionary *ZCJSONDictionaryFromData(NSData *data) {
    if (data.length == 0) {
        return nil;
    }
    id object = ZCJSONParseData(data);
    return [object isKindOfClass:[NSDictionary class]] ? (NSDictionary *)object : nil;
}

static NSString *ZCJSONStringFromDictionary(NSDictionary *dict) {
    if (!ZCJSONIsValidObject(dict)) {
        return nil;
    }
    NSData *data = ZCJSONSerializeObject(dict);
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

static BOOL ZCIsAuthErrorMessage(NSString *message) {
    if (message.length == 0) {
        return NO;
    }
    if ([message rangeOfString:@"未登录"].location != NSNotFound ||
        [message rangeOfString:@"登录已过期"].location != NSNotFound ||
        [message rangeOfString:@"会话已过期"].location != NSNotFound ||
        [message rangeOfString:@"会话过期"].location != NSNotFound ||
        [message rangeOfString:@"请先登录"].location != NSNotFound ||
        [message rangeOfString:@"重新登录"].location != NSNotFound) {
        return YES;
    }
    NSString *lower = [message lowercaseString];
    return [lower rangeOfString:@"session expired"].location != NSNotFound ||
           [lower rangeOfString:@"invalid session"].location != NSNotFound;
}

// 站点 CSRF 失效（例如后台挂起一段时间后）返回「安全校验失败，请刷新页面重试」。
// 这不是登录失效：先重新拉取页面 CSRF 并重试一次，失败后再走会话恢复确认。
static BOOL ZCIsCSRFErrorMessage(NSString *message) {
    if (message.length == 0) {
        return NO;
    }
    if ([message rangeOfString:@"安全校验失败"].location != NSNotFound ||
        [message rangeOfString:@"刷新页面重试"].location != NSNotFound) {
        return YES;
    }
    NSString *lower = [message lowercaseString];
    return [lower rangeOfString:@"csrf"].location != NSNotFound;
}

typedef void (^ZCActionCompletion)(NSDictionary *response, NSError *error);

@interface ZCRemoteService () <ZCWebSocketDelegate>
@property (nonatomic, copy, readwrite) NSString *currentUserID;
@property (nonatomic, copy, readwrite) NSString *currentUsername;
@property (nonatomic, copy, readwrite) NSString *currentUserAvatar;
@property (nonatomic, copy, readwrite) NSString *currentUserEmail;
@property (nonatomic, assign, readwrite) BOOL invisibleEnabled;
@property (nonatomic, strong, readwrite) NSDate *invisibleUntil;
@property (nonatomic, assign, readwrite) BOOL accountSearchable;
@property (nonatomic, copy, readwrite) NSString *officialUserID;
@property (nonatomic, copy, readwrite) NSString *officialUsername;
@property (nonatomic, copy, readwrite) NSString *officialAvatar;
@property (nonatomic, strong, readwrite) NSArray *contacts;
@property (nonatomic, assign, readwrite) NSInteger zPointsBalance;
@property (nonatomic, assign, readwrite) BOOL checkinToday;
@property (nonatomic, assign, readwrite) NSInteger checkinStreak;
@property (nonatomic, assign, readwrite) NSInteger checkinGain;
@property (nonatomic, copy, readwrite) NSString *siteNotice;
@property (nonatomic, assign, readwrite) NSInteger giftPending;
@property (nonatomic, assign, readwrite) NSInteger giftClaimed;
@property (nonatomic, assign, readwrite) NSInteger giftPoints;
@property (nonatomic, strong, readwrite) NSArray *discoverSites;
@property (nonatomic, strong) NSMutableDictionary *groupSearchableMap;
@property (nonatomic, strong) NSMutableDictionary *groupRecMap;

@property (nonatomic, strong) ZCStore *store;
@property (nonatomic, copy) NSString *storeAccountKey;
@property (nonatomic, strong) NSMutableDictionary *contactsByID;
@property (nonatomic, strong) NSMutableDictionary *avatarsByUserID;
@property (nonatomic, strong) NSMutableDictionary *unreadByPeer;
@property (nonatomic, copy) NSString *csrfToken;
@property (nonatomic, strong) NSDate *csrfTokenUpdatedAt;
@property (nonatomic, assign) BOOL refreshingCSRF;
@property (nonatomic, strong) NSMutableArray *csrfRefreshCompletions;
@property (nonatomic, copy) NSString *wsURLString;
@property (nonatomic, copy) NSString *wsToken;
@property (nonatomic, strong) ZCWebSocket *socket;
@property (nonatomic, copy) NSString *activePeerID;
@property (nonatomic, assign) BOOL loggedIn;
@property (nonatomic, assign) BOOL onlineRequestInFlight;
@property (nonatomic, assign) long long lastPrivateMsgID;
@property (nonatomic, assign) long long lastGroupMsgID;
@property (nonatomic, assign) NSInteger seqCounter;
@property (nonatomic, strong) NSMutableDictionary *seqPeerMap;
@property (nonatomic, strong) NSMutableDictionary *ackTimers;
@property (nonatomic, strong) NSMutableArray *pendingFrames;
@property (nonatomic, strong) NSTimer *pingTimer;
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, strong) NSTimer *reconnectTimer;
@property (nonatomic, strong) NSDate *lastPongAt;
@property (nonatomic, assign) NSInteger reconnectDelay;
@property (nonatomic, assign) NSInteger failCount;
@property (nonatomic, assign) BOOL refreshingToken;
@property (nonatomic, assign) NSInteger refreshGeneration;
@property (nonatomic, strong) NSTimer *refreshTokenWatchdog;
@property (nonatomic, assign) BOOL intentionalDisconnect;
@property (nonatomic, assign, readwrite) BOOL accountMuted;
@property (nonatomic, copy, readwrite) NSString *muteUntilText;
@property (nonatomic, copy, readwrite) NSString *muteReasonText;
@property (nonatomic, assign, readwrite) NSInteger carePushCount;
@property (nonatomic, assign, readwrite) NSInteger careExtendCost;
@property (nonatomic, strong) NSMutableDictionary *pinnedChats;
@property (nonatomic, strong) NSMutableDictionary *mutedChats;
@property (nonatomic, assign) BOOL syncing;
@property (nonatomic, strong) NSMutableSet *careSeenMessageIDs;
// 离线缓存与后台会话恢复（全部在主线程读写，HTTP 回调统一切回主线程）
@property (nonatomic, assign, readwrite) BOOL cachedSessionAvailable;
@property (nonatomic, assign) BOOL sessionRestorePending;
@property (nonatomic, assign) BOOL sessionCookiesRestored;
@property (nonatomic, assign) BOOL resumeLoopRunning;
@property (nonatomic, assign) BOOL resumeAttemptInFlight;
@property (nonatomic, assign) BOOL resumePreferFreshHTML;
@property (nonatomic, assign) NSInteger resumeGeneration;
@property (nonatomic, assign) NSInteger offlineSnapshotGeneration;
@property (nonatomic, assign) NSInteger resumeAuthStrikes;
@property (nonatomic, strong) NSDate *lastResumeAuthStrikeAt;
@property (nonatomic, assign) NSTimeInterval resumeRetryDelay;
@property (nonatomic, strong) NSTimer *sessionRetryTimer;
@property (nonatomic, strong) NSMutableArray *resumeCompletions;
@property (nonatomic, strong) NSDictionary *pendingOfflineSnapshot;
@property (nonatomic, assign) BOOL offlineSnapshotWriteScheduled;
@property (nonatomic, assign) NSTimeInterval lastCookieSaveAt;
- (void)postAction:(NSString *)action
            params:(NSDictionary *)params
 notifyAuthFailure:(BOOL)notifyAuthFailure
    allowCSRFRetry:(BOOL)allowCSRFRetry
        completion:(ZCActionCompletion)completion;
- (void)refreshCSRFTokenWithCompletion:(void (^)(NSInteger status))completion;
@end

@implementation ZCRemoteService

- (instancetype)init {
    self = [super init];
    if (self) {
        _contactsByID = [NSMutableDictionary dictionary];
        _avatarsByUserID = [NSMutableDictionary dictionary];
        _unreadByPeer = [NSMutableDictionary dictionary];
        _seqPeerMap = [NSMutableDictionary dictionary];
        _ackTimers = [NSMutableDictionary dictionary];
        _pendingFrames = [NSMutableArray array];
        _csrfRefreshCompletions = [NSMutableArray array];
        _pinnedChats = [NSMutableDictionary dictionary];
        _mutedChats = [NSMutableDictionary dictionary];
        _careSeenMessageIDs = [NSMutableSet set];
        _careExtendCost = 30;
        _reconnectDelay = 1;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(appDidBecomeActive:)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(storeDidLoad:)
                                                     name:ZCStoreDidLoadNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopTimers];
    for (NSNumber *key in [self.ackTimers allKeys]) {
        [self.ackTimers[key] invalidate];
    }
    [self.ackTimers removeAllObjects];
    [self closeSocketQuietly];
}

- (BOOL)connected {
    return self.socket != nil && self.socket.isOpen;
}

- (BOOL)sessionOnline {
    return self.loggedIn && !self.sessionRestorePending;
}

#pragma mark - Helpers

- (NSDictionary *)actionHeaders {
    return @{
        @"Origin": kZChatOrigin,
        @"Referer": [kZChatOrigin stringByAppendingString:@"/"],
        @"X-Requested-With": @"XMLHttpRequest",
        @"Accept": @"application/json, text/javascript, */*; q=0.01"
    };
}

- (void)postAction:(NSString *)action params:(NSDictionary *)params completion:(ZCActionCompletion)completion {
    // 普通业务请求默认不直接销毁会话：单次 Auth 文案只回调业务错误，同时触发后台会话恢复。
    [self postAction:action params:params notifyAuthFailure:NO allowCSRFRetry:YES completion:completion];
}

// notifyAuthFailure=NO 时偶发认证提示只回调给业务层，并交给后台会话恢复二次确认。
- (void)postAction:(NSString *)action
            params:(NSDictionary *)params
 notifyAuthFailure:(BOOL)notifyAuthFailure
        completion:(ZCActionCompletion)completion {
    [self postAction:action params:params notifyAuthFailure:notifyAuthFailure allowCSRFRetry:YES completion:completion];
}

// 重新拉取站点页面上的 CSRF token；同一时刻只发一个 GET，多个等待者共享结果。
// status: 1 = 已拿到新 token；-1 = 被重定向到 ZeroID 登录页（会话失效）；0 = 网络/解析失败。
- (void)refreshCSRFTokenWithCompletion:(void (^)(NSInteger status))completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refreshCSRFTokenWithCompletion:completion];
        });
        return;
    }
    if (!self.csrfRefreshCompletions) self.csrfRefreshCompletions = [NSMutableArray array];
    if (completion) [self.csrfRefreshCompletions addObject:[completion copy]];
    if (self.refreshingCSRF) return;
    self.refreshingCSRF = YES;
    NSDictionary *headers = @{@"Accept": @"text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"};
    [[ZCHTTPClient sharedClient] GET:kZChatBaseURL headers:headers completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        void (^finish)(void) = ^{
            self.refreshingCSRF = NO;
            NSString *finalHost = [[response.URL host] lowercaseString];
            BOOL offSite = finalHost.length > 0 && ![finalHost isEqualToString:@"zchat.appdoge.cn"];
            NSInteger status = 0;
            if (!error && !offSite) {
                NSString *html = data.length > 0 ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
                NSString *token = ZCExtractCSRFToken(html);
                if (token.length > 0 && (self.loggedIn || self.sessionRestorePending)) {
                    self.csrfToken = token;
                    self.csrfTokenUpdatedAt = [NSDate date];
                    [[ZCSession sharedSession] setOnlineCSRFToken:token];
                    status = 1;
                }
            } else if (!error && offSite) {
                status = -1;
            }
            NSArray *blocks = [self.csrfRefreshCompletions copy];
            [self.csrfRefreshCompletions removeAllObjects];
            for (void (^block)(NSInteger) in blocks) {
                block(status);
            }
        };
        if ([NSThread isMainThread]) finish(); else dispatch_async(dispatch_get_main_queue(), finish);
    }];
}

- (void)postAction:(NSString *)action
            params:(NSDictionary *)params
 notifyAuthFailure:(BOOL)notifyAuthFailure
    allowCSRFRetry:(BOOL)allowCSRFRetry
        completion:(ZCActionCompletion)completion {
    NSMutableDictionary *allParams = [NSMutableDictionary dictionary];
    allParams[@"action"] = action ?: @"";
    if (self.csrfToken.length > 0) {
        allParams[@"csrf_token"] = self.csrfToken;
    }
    if (params) {
        [allParams addEntriesFromDictionary:params];
    }
    [[ZCHTTPClient sharedClient] POSTForm:kZChatBaseURL
                               parameters:allParams
                                  headers:[self actionHeaders]
                               completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        if (response.statusCode >= 500) {
            if (completion) {
                completion(nil, ZCMakeError(ZCChatServiceErrorServer, [NSString stringWithFormat:@"服务器错误（%ld）", (long)response.statusCode]));
            }
            return;
        }
        NSDictionary *json = ZCJSONDictionaryFromData(data);
        if (!json) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, @"服务器返回数据异常"));
            return;
        }
        id successValue = json[@"success"];
        BOOL ok = NO;
        if ([successValue isKindOfClass:[NSNumber class]]) {
            ok = [successValue boolValue];
        } else if ([successValue isKindOfClass:[NSString class]]) {
            ok = [successValue boolValue] || [[successValue lowercaseString] isEqualToString:@"true"];
        }
        if (!ok) {
            NSString *message = ZCStringValue(json[@"msg"]);
            NSDictionary *failData = [json[@"data"] isKindOfClass:[NSDictionary class]] ? json[@"data"] : nil;
            if ([failData[@"muted"] boolValue]) {
                [self applyAccountMutedFlag:YES
                                  muteUntil:ZCStringValue(failData[@"muteUntil"] ?: failData[@"mute_until"])
                                 muteReason:ZCStringValue(failData[@"muteReason"] ?: failData[@"mute_reason"])];
            }
            if (ZCIsCSRFErrorMessage(message)) {
                if (allowCSRFRetry && self.loggedIn) {
                    [self refreshCSRFTokenWithCompletion:^(NSInteger status) {
                        if (status == 1 && self.loggedIn) {
                            [self postAction:action
                                      params:params
                           notifyAuthFailure:notifyAuthFailure
                              allowCSRFRetry:NO
                                  completion:completion];
                        } else if (status == -1) {
                            if (self.loggedIn && !self.sessionRestorePending) {
                                [self startSessionReauthenticationWithMessage:message];
                            }
                            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, message.length > 0 ? message : @"安全校验失败，请重新登录"));
                        } else {
                            // 网络抖动导致暂时拿不到新 token：保留会话，交给调用方重试。
                            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorServer, message.length > 0 ? message : @"请求失败"));
                        }
                    }];
                    return;
                }
                if (self.loggedIn && !self.sessionRestorePending) {
                    [self startSessionReauthenticationWithMessage:message];
                }
                if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, message.length > 0 ? message : @"安全校验失败，请重新登录"));
                return;
            }
            if (ZCIsAuthErrorMessage(message)) {
                if (notifyAuthFailure && self.loggedIn) {
                    [self notifySessionExpiredWithMessage:(message.length > 0 ? message : @"登录已过期，请重新登录")];
                } else if (self.loggedIn && !self.sessionRestorePending) {
                    [self startSessionReauthenticationWithMessage:message];
                }
                if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, message.length > 0 ? message : @"登录已过期，请重新登录"));
                return;
            }
            if (completion) {
                completion(nil, ZCMakeError(ZCChatServiceErrorServer, message.length > 0 ? message : @"请求失败"));
            }
            return;
        }
        if (self.loggedIn) [self saveCookiesIfNeeded];
        if (completion) {
            completion(json, nil);
        }
    }];
}

// get_initial_data 是幂等的，弱网下按 1s / 2s / 4s 退避重试，避免一次抖动就登录失败或掉线。
- (void)loadInitialDataWithAttempts:(NSInteger)attemptsLeft completion:(ZCActionCompletion)completion {
    [self postAction:@"get_initial_data" params:@{} notifyAuthFailure:NO completion:^(NSDictionary *response, NSError *error) {
        if (error && ZCIsTransientError(error) && attemptsLeft > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((attemptsLeft == 3 ? 1.0 : (attemptsLeft == 2 ? 2.0 : 4.0)) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self loadInitialDataWithAttempts:attemptsLeft - 1 completion:completion];
            });
            return;
        }
        if (completion) completion(response, error);
    }];
}

- (void)postMultipartAction:(NSString *)action
                     params:(NSDictionary *)params
                  fileField:(NSString *)fileField
                   fileName:(NSString *)fileName
                   mimeType:(NSString *)mimeType
                   fileData:(NSData *)fileData
                 completion:(ZCActionCompletion)completion {
    NSMutableDictionary *allParams = [NSMutableDictionary dictionary];
    allParams[@"action"] = action ?: @"";
    if (self.csrfToken.length > 0) allParams[@"csrf_token"] = self.csrfToken;
    if (params) [allParams addEntriesFromDictionary:params];
    [[ZCHTTPClient sharedClient] POSTMultipart:kZChatBaseURL
                                    parameters:allParams
                                     fileField:fileField
                                      fileName:fileName
                                      mimeType:mimeType
                                      fileData:fileData
                                       headers:[self actionHeaders]
                                    completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        if (response.statusCode >= 500) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorServer,
                [NSString stringWithFormat:@"服务器错误（%ld）", (long)response.statusCode]));
            return;
        }
        NSDictionary *json = ZCJSONDictionaryFromData(data);
        if (!json) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, @"服务器返回数据异常"));
            return;
        }
        id successValue = json[@"success"];
        BOOL ok = [successValue isKindOfClass:[NSNumber class]] ? [successValue boolValue]
            : ([successValue boolValue] || [[ZCStringValue(successValue) lowercaseString] isEqualToString:@"true"]);
        if (!ok) {
            NSString *message = ZCStringValue(json[@"msg"]);
            if (ZCIsCSRFErrorMessage(message) || ZCIsAuthErrorMessage(message)) {
                if (self.loggedIn && !self.sessionRestorePending) {
                    [self startSessionReauthenticationWithMessage:message];
                }
                if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, message.length > 0 ? message : @"登录已过期，请重新登录"));
                return;
            }
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorServer, message.length > 0 ? message : @"请求失败"));
            return;
        }
        if (completion) completion(json, nil);
    }];
}

- (void)applyAccountMutedFlag:(BOOL)muted muteUntil:(NSString *)until muteReason:(NSString *)reason {
    BOOL changed = (self.accountMuted != muted);
    self.accountMuted = muted;
    if (muted) {
        if (until.length > 0) self.muteUntilText = until;
        if (reason.length > 0) self.muteReasonText = reason;
    } else {
        self.muteUntilText = nil;
        self.muteReasonText = nil;
    }
    if (changed) {
        [[NSNotificationCenter defaultCenter] postNotificationName:ZCServiceMuteStateDidChangeNotification
                                                            object:self];
    }
}

- (NSString *)pinMuteMapKeyForPeerID:(NSString *)peerID {
    if (ZCIsGroupChatKey(peerID)) return peerID;
    return [NSString stringWithFormat:@"private_%@", peerID ?: @""];
}

- (void)applyPinMuteMapsToContact:(ZCContact *)contact {
    NSString *key = [self pinMuteMapKeyForPeerID:contact.userID];
    id pinEntry = self.pinnedChats[key];
    contact.pinned = pinEntry != nil && pinEntry != [NSNull null];
    if (contact.pinned && [pinEntry isKindOfClass:[NSDictionary class]]) {
        contact.pinnedAt = ZCStringValue(pinEntry[@"pinned_at"]);
    } else {
        contact.pinnedAt = nil;
    }
    id muteEntry = self.mutedChats[key];
    contact.muted = muteEntry != nil && muteEntry != [NSNull null];
}

- (NSError *)sendBlockErrorForPeer:(NSString *)peerID {
    if (self.accountMuted) {
        NSString *detail = self.muteReasonText.length > 0 ? [NSString stringWithFormat:@"（%@）", self.muteReasonText] : @"";
        return ZCMakeError(ZCChatServiceErrorServer, [NSString stringWithFormat:@"账号已被禁言%@，暂时无法发送消息", detail]);
    }
    ZCContact *contact = self.contactsByID[peerID];
    if (ZCIsGroupChatKey(peerID) && contact.banned) {
        return ZCMakeError(ZCChatServiceErrorServer, @"该群聊已被封禁，无法发送消息");
    }
    return nil;
}

- (void)notifySessionExpiredWithMessage:(NSString *)message {
    [self cancelSessionRestore];
    [self stopTimers];
    [self closeSocketQuietly];
    self.loggedIn = NO;
    NSDictionary *info = message.length > 0 ? @{ZCErrorMessageKey: message} : nil;
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCServiceSessionDidExpireNotification
                                                        object:self
                                                      userInfo:info];
}

- (NSString *)previewForLastMessage:(ZCMessage *)message peerID:(NSString *)peerID {
    if (!message) {
        return nil;
    }
    NSString *preview = [message previewText];
    if ([message isOutgoingForUser:self.currentUserID]) {
        return [NSString stringWithFormat:@"我: %@", preview];
    }
    if (ZCIsGroupChatKey(peerID) && message.senderName.length > 0) {
        return [NSString stringWithFormat:@"%@: %@", message.senderName, preview];
    }
    return preview;
}

- (void)notifyMessagesChangedForPeer:(NSString *)peerID {
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCServiceMessagesDidChangeNotification
                                                        object:self
                                                      userInfo:@{ZCPeerIDKey: peerID ?: @""}];
}

- (void)notifyContactsChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCServiceContactsDidChangeNotification
                                                        object:self
                                                      userInfo:nil];
}

- (void)notifyConnectionChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCServiceConnectionDidChangeNotification
                                                        object:self
                                                      userInfo:nil];
}

- (void)sortContactsAndNotify:(BOOL)notify {
    NSArray *sorted = [[self.contactsByID allValues] sortedArrayUsingComparator:^NSComparisonResult(ZCContact *a, ZCContact *b) {
        if (a.pinned != b.pinned) {
            return a.pinned ? NSOrderedAscending : NSOrderedDescending;
        }
        NSTimeInterval ta = a.lastTime ? [a.lastTime timeIntervalSince1970] : 0;
        NSTimeInterval tb = b.lastTime ? [b.lastTime timeIntervalSince1970] : 0;
        if (ta > tb) {
            return NSOrderedAscending;
        }
        if (ta < tb) {
            return NSOrderedDescending;
        }
        return [a.displayName compare:b.displayName];
    }];
    self.contacts = sorted;
    if (notify) {
        [self notifyContactsChanged];
    }
}

- (void)refreshContactPreview:(ZCContact *)contact {
    if (!contact) {
        return;
    }
    ZCMessage *last = [self.store lastMessageForPeer:contact.userID];
    if (last && (!contact.lastTime || [last.createdAt compare:contact.lastTime] != NSOrderedAscending)) {
        contact.lastMessage = [self previewForLastMessage:last peerID:contact.userID];
        contact.lastTime = last.createdAt;
    }
    contact.unreadCount = [self.unreadByPeer[contact.userID] integerValue];
}

- (void)updateContact:(ZCContact *)contact withMessage:(ZCMessage *)message {
    if (!contact || !message) {
        return;
    }
    if (!contact.lastTime || [message.createdAt compare:contact.lastTime] != NSOrderedAscending) {
        contact.lastMessage = [self previewForLastMessage:message peerID:contact.userID];
        contact.lastTime = message.createdAt;
    }
}

- (ZCContact *)ensureContactForPeerIfOfficial:(NSString *)peerID {
    ZCContact *contact = self.contactsByID[peerID];
    if (contact) {
        return contact;
    }
    if (peerID.length == 0 || self.officialUserID.length == 0 || ![peerID isEqualToString:self.officialUserID]) {
        return nil;
    }
    contact = [[ZCContact alloc] init];
    contact.userID = peerID;
    contact.chatType = @"private";
    contact.username = self.officialUsername.length > 0 ? self.officialUsername : @"巨信ZChat";
    contact.displayName = contact.username;
    contact.avatarPath = self.officialAvatar;
    contact.isFriend = YES;
    contact.online = YES;
    self.contactsByID[peerID] = contact;
    return contact;
}

- (NSString *)avatarForUserID:(NSString *)userID {
    if (userID.length == 0) {
        return nil;
    }
    if (self.currentUserID.length > 0 && [userID isEqualToString:self.currentUserID] && self.currentUserAvatar.length > 0) {
        return self.currentUserAvatar;
    }
    NSString *avatar = self.avatarsByUserID[userID];
    if (avatar.length > 0) {
        return avatar;
    }
    ZCContact *contact = self.contactsByID[userID];
    if (contact.avatarPath.length > 0) {
        return contact.avatarPath;
    }
    return nil;
}

- (ZCMessage *)messageFromOfficialDictionary:(NSDictionary *)dict {
    ZCMessage *message = [[ZCMessage alloc] init];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return message;
    }
    message.messageID = ZCStringValue(dict[@"id"]);
    message.fromID = ZCStringValue(dict[@"sender_id"]);
    message.toID = ZCStringValue(dict[@"receiver_id"]);
    message.senderName = ZCStringValue(dict[@"sender_name"]);
    NSString *senderAvatar = ZCStringValue(dict[@"sender_avatar"]);
    if (senderAvatar.length == 0) {
        senderAvatar = [self avatarForUserID:message.fromID];
    }
    message.senderAvatar = senderAvatar;
    NSString *content = ZCStringValue(dict[@"content"]);
    if (content.length == 0) {
        content = ZCStringValue(dict[@"image_url"]);
    }
    message.text = content;
    NSString *type = ZCStringValue(dict[@"msg_type"]);
    message.msgType = type.length > 0 ? type : @"text";
    id recalled = dict[@"is_recalled"];
    if ([recalled isKindOfClass:[NSNumber class]]) {
        message.recalled = [recalled boolValue];
    } else {
        message.recalled = [ZCStringValue(recalled) isEqualToString:@"1"];
    }
    NSDate *date = ZCParseServerDate(ZCStringValue(dict[@"created_at"]));
    message.createdAt = date ?: [NSDate date];
    message.pending = NO;
    message.failed = NO;
    return message;
}

#pragma mark - Auth

- (void)fetchHTMLWithAttempts:(NSInteger)attemptsLeft
                          URL:(NSString *)urlString
                      headers:(NSDictionary *)headers
                   completion:(void (^)(NSData *data, NSHTTPURLResponse *response, NSError *error))completion {
    [[ZCHTTPClient sharedClient] GET:urlString headers:headers completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        if (error && ZCIsTransientError(error) && attemptsLeft > 0) {
            NSTimeInterval delay = attemptsLeft >= 2 ? 1.0 : 2.0;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self fetchHTMLWithAttempts:attemptsLeft - 1 URL:urlString headers:headers completion:completion];
            });
            return;
        }
        if (completion) completion(data, response, error);
    }];
}

- (void)loginWithUsername:(NSString *)username
                 password:(NSString *)password
                 remember:(BOOL)remember
               completion:(ZCLoginCompletion)completion {
    if (username.length == 0 || password.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"请输入账号和密码"));
        return;
    }
    [self cancelSessionRestore];
    ZCEventTrace(@"remote_login_begin");
    [[ZCSession sharedSession] clearOfficialCookies];

    NSDictionary *htmlHeaders = @{
        @"Accept": @"text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        @"Referer": [kZeroIDOrigin stringByAppendingString:@"/"]
    };
    [self fetchHTMLWithAttempts:2 URL:kZeroIDLoginPage headers:htmlHeaders completion:^(NSData *pageData, NSHTTPURLResponse *pageResponse, NSError *pageError) {
        if (pageError) {
            if (completion) completion(nil, pageError);
            return;
        }
        ZCEventTrace(@"remote_login_page_ok");
        NSString *pageHTML = [[NSString alloc] initWithData:pageData encoding:NSUTF8StringEncoding];
        // 兼容 <input name="csrf"> 属性顺序颠倒与 window.ZC_CSRF 等多种页面写法。
        NSString *csrf = ZCExtractCSRFToken(pageHTML);
        if (csrf.length == 0) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, @"无法解析登录页面，请稍后重试"));
            return;
        }
        NSMutableDictionary *params = [NSMutableDictionary dictionaryWithDictionary:@{
            @"form_action": @"login",
            @"csrf": csrf,
            @"app": @"zchat",
            @"username": username,
            @"password": password
        }];
        if (remember) {
            params[@"remember"] = @"1";
        }
        NSDictionary *loginHeaders = @{
            @"Origin": kZeroIDOrigin,
            @"Referer": kZeroIDLoginPage,
            @"Accept": @"text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        };
        [[ZCHTTPClient sharedClient] POSTForm:kZeroIDLoginAction parameters:params headers:loginHeaders completion:^(NSData *loginData, NSHTTPURLResponse *loginResponse, NSError *loginError) {
            if (loginError && ZCIsTransientError(loginError)) {
                // 登录表单 POST 遇瞬时网络错误可安全重试一次。
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [[ZCHTTPClient sharedClient] POSTForm:kZeroIDLoginAction parameters:params headers:loginHeaders completion:^(NSData *retryData, NSHTTPURLResponse *retryResponse, NSError *retryError) {
                        [self handleLoginResponseData:retryData error:retryError remember:remember completion:completion];
                    }];
                });
                return;
            }
            [self handleLoginResponseData:loginData error:loginError remember:remember completion:completion];
        }];
    }];
}

- (void)handleLoginResponseData:(NSData *)loginData
                          error:(NSError *)loginError
                       remember:(BOOL)remember
                     completion:(ZCLoginCompletion)completion {
    if (loginError) {
        if (completion) completion(nil, loginError);
        return;
    }
    ZCEventTrace(@"remote_login_post_done");
    NSString *loginHTML = [[NSString alloc] initWithData:loginData encoding:NSUTF8StringEncoding];
    // ZeroID 登录失败会 302 回登录页并在 window.ZC_FLASH_ERR 中给出「账号或密码不正确」等明确原因；
    // 失败页同样包含登录表单的 <input name="csrf">，必须先判断 FLASH_ERR 再认定成功。
    NSString *flashError = ZCExtractFlashError(loginHTML);
    if (flashError.length > 0) {
        ZCEventTrace(@"remote_login_flash_error");
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, flashError));
        return;
    }
    NSString *token = ZCExtractSiteCSRFToken(loginHTML);
    if (token.length == 0) {
        ZCEventTrace(@"remote_login_missing_csrf");
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"登录失败，请检查账号和密码"));
        return;
    }
    self.csrfToken = token;
    self.csrfTokenUpdatedAt = [NSDate date];
    [self loadInitialDataWithAttempts:3 completion:^(NSDictionary *response, NSError *error) {
        ZCEventTrace(error ? @"remote_login_initial_error" : @"remote_login_initial_done");
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = response[@"data"];
        if (![data isKindOfClass:[NSDictionary class]]) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, @"服务器返回数据异常"));
            return;
        }
        [self applyInitialData:data];
        self.loggedIn = YES;
        [[ZCSession sharedSession] saveOnlineUsername:self.currentUsername userID:self.currentUserID remember:remember];
        [[ZCSession sharedSession] saveOfficialCookies];
        [self startPolling];
        [self connectWebSocket];
        [[ZCSession sharedSession] setOnlineCSRFToken:self.csrfToken];
        self.lastCookieSaveAt = [NSDate timeIntervalSinceReferenceDate];
        [self notifyConnectionChanged];
        if (completion) {
            completion(@{@"uid": self.currentUserID ?: @"", @"username": self.currentUsername ?: @""}, nil);
        }
    }];
}

#pragma mark - Offline snapshot & background session recovery

- (void)restoreOfficialCookiesIfNeeded {
    if (self.sessionCookiesRestored) return;
    self.sessionCookiesRestored = YES;
    [[ZCSession sharedSession] restoreOfficialCookies];
}

- (NSString *)offlineSnapshotDirectory {
    NSArray *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *docDir = documents.count > 0 ? documents[0] : NSTemporaryDirectory();
    return [[docDir stringByAppendingPathComponent:@"ZChat"] stringByAppendingPathComponent:@"OfflineInitial"];
}

- (NSString *)offlineSnapshotPathForAccount:(NSString *)account {
    if (account.length == 0) return nil;
    return [[[self offlineSnapshotDirectory] stringByAppendingPathComponent:ZCStableHashHex(account)] stringByAppendingPathExtension:@"json"];
}

- (NSDictionary *)offlineSnapshotDictionaryFromInitialData:(NSDictionary *)data {
    if (![data isKindOfClass:[NSDictionary class]]) return nil;
    NSMutableDictionary *clean = [NSMutableDictionary dictionaryWithCapacity:data.count];
    for (id key in data) {
        NSString *keyString = ZCStringValue(key);
        if ([keyString isEqualToString:@"wsUrl"] || [keyString isEqualToString:@"wsToken"] ||
            [keyString rangeOfString:@"csrf" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [keyString rangeOfString:@"token" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [keyString isEqualToString:@"password"]) {
            continue;
        }
        id value = data[key];
        if (value && value != [NSNull null]) clean[key] = value;
    }
    return clean.count > 0 ? [clean copy] : nil;
}

// 只在后台队列序列化与原子写盘；连续多次更新只保留最新一份快照。
- (void)scheduleSaveOfflineSnapshotWithData:(NSDictionary *)data {
    NSDictionary *snapshot = [self offlineSnapshotDictionaryFromInitialData:data];
    if (!snapshot) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self scheduleSaveOfflineSnapshotWithData:data]; });
        return;
    }
    @synchronized (self) {
        self.pendingOfflineSnapshot = snapshot;
        if (self.offlineSnapshotWriteScheduled) return;
        self.offlineSnapshotWriteScheduled = YES;
    }
    NSString *account = self.currentUserID.length > 0 ? self.currentUserID : self.currentUsername;
    NSString *dir = [self offlineSnapshotDirectory];
    NSString *path = [self offlineSnapshotPathForAccount:account];
    if (path.length == 0) {
        self.pendingOfflineSnapshot = nil;
        self.offlineSnapshotWriteScheduled = NO;
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        @autoreleasepool {
            [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        }
        for (;;) {
            BOOL stop = NO;
            @autoreleasepool {
                NSDictionary *next = nil;
                @synchronized (self) {
                    next = self.pendingOfflineSnapshot;
                    self.pendingOfflineSnapshot = nil;
                    if (!next) {
                        self.offlineSnapshotWriteScheduled = NO;
                        stop = YES;
                    }
                }
                if (!stop) {
                    NSData *encoded = ZCJSONSerializeObject(next);
                    if (encoded.length > 0) {
                        [encoded writeToFile:path atomically:YES];
                    }
                }
            }
            if (stop) break;
        }
    });
}

- (void)storeDidLoad:(NSNotification *)notification {
    if (notification.object != self.store) return;
    void (^apply)(void) = ^{
        for (ZCContact *contact in [self.contactsByID allValues]) {
            [self refreshContactPreview:contact];
        }
        [self sortContactsAndNotify:YES];
    };
    if ([NSThread isMainThread]) apply(); else dispatch_async(dispatch_get_main_queue(), apply);
}

- (void)prepareOfflineSessionForColdStart {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self prepareOfflineSessionForColdStart]; });
        return;
    }
    ZCSession *session = [ZCSession sharedSession];
    [self restoreOfficialCookiesIfNeeded];
    NSString *uid = [session onlineUserID];
    NSString *username = [session onlineUsername];
    if (uid.length > 0) self.currentUserID = uid;
    if (username.length > 0) self.currentUsername = username;
    if (self.csrfToken.length == 0) {
        self.csrfToken = [session onlineCSRFToken];
        self.csrfTokenUpdatedAt = nil;
    }
    self.sessionRestorePending = YES;
    self.cachedSessionAvailable = YES;
    self.offlineSnapshotGeneration += 1;
    NSInteger snapshotGeneration = self.offlineSnapshotGeneration;
    if (uid.length > 0 && (!self.store || ![self.storeAccountKey isEqualToString:uid])) {
        self.store = [[ZCStore alloc] initWithAccountKey:uid];
        self.storeAccountKey = uid;
    }
    NSString *account = uid.length > 0 ? uid : username;
    NSString *path = [self offlineSnapshotPathForAccount:account];
    [self notifyConnectionChanged];
    if (path.length == 0) return;
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSData *data = [NSData dataWithContentsOfFile:path];
            NSDictionary *snapshot = data.length > 0 ? ZCJSONDictionaryFromData(data) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                ZCRemoteService *strongSelf = [weakSelf object];
                if (!strongSelf || strongSelf.loggedIn || snapshotGeneration != strongSelf.offlineSnapshotGeneration) return;
                if (![snapshot isKindOfClass:[NSDictionary class]]) return;
                [strongSelf applyInitialData:snapshot persistSnapshot:NO];
                strongSelf.cachedSessionAvailable = YES;
                [strongSelf notifyConnectionChanged];
            });
        }
    });
}

- (void)cancelSessionRestore {
    self.resumeGeneration += 1;
    self.offlineSnapshotGeneration += 1;
    self.sessionRestorePending = NO;
    self.resumeLoopRunning = NO;
    self.resumeAttemptInFlight = NO;
    self.resumeAuthStrikes = 0;
    [self.sessionRetryTimer invalidate];
    self.sessionRetryTimer = nil;
    [self.resumeCompletions removeAllObjects];
}

- (void)saveCookiesIfNeeded {
    if (!self.loggedIn) return;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (self.lastCookieSaveAt > 0 && now - self.lastCookieSaveAt < 45.0) return;
    self.lastCookieSaveAt = now;
    [[ZCSession sharedSession] saveOfficialCookies];
    [[ZCSession sharedSession] setOnlineCSRFToken:self.csrfToken];
}

- (void)resumeWithCompletion:(ZCLoginCompletion)completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self resumeWithCompletion:completion]; });
        return;
    }
    ZCSession *session = [ZCSession sharedSession];
    [self restoreOfficialCookiesIfNeeded];
    if (![session hasSavedOnlineCookies]) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"登录已过期，请重新登录"));
        return;
    }
    [self startSessionResumeLoopWithCompletion:completion preferFreshHTML:NO];
}

// 在线状态收到单次 Auth 响应时，保留缓存页面并静默重建会话，不弹窗、不清 Cookie。
- (void)startSessionReauthenticationWithMessage:(NSString *)message {
    void (^begin)(void) = ^{
        if (self.sessionRestorePending) return;
        ZCSession *session = [ZCSession sharedSession];
        // remember=NO 的会话仍可能保留在内存 Cookie 中，允许在线期间自助恢复；
        // 冷启动恢复则由 resumeWithCompletion 检查持久 Cookie。
        if (![session hasSavedOnlineCookies]) {
            NSHTTPCookieStorage *storage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
            BOOL hasLiveCookie = NO;
            for (NSHTTPCookie *cookie in [storage cookies]) {
                if ([cookie.domain.lowercaseString rangeOfString:@"appdoge.cn"].location != NSNotFound &&
                    (!cookie.expiresDate || [cookie.expiresDate timeIntervalSinceNow] > 0)) {
                    hasLiveCookie = YES;
                    break;
                }
            }
            if (!hasLiveCookie) {
                [self notifySessionExpiredWithMessage:(message.length > 0 ? message : @"登录已过期，请重新登录")];
                return;
            }
        }
        [self startSessionResumeLoopWithCompletion:nil preferFreshHTML:YES];
    };
    if ([NSThread isMainThread]) begin(); else dispatch_async(dispatch_get_main_queue(), begin);
}

- (void)startSessionResumeLoopWithCompletion:(ZCLoginCompletion)completion preferFreshHTML:(BOOL)preferFreshHTML {
    NSAssert([NSThread isMainThread], @"session resume must run on main thread");
    if (!self.resumeCompletions) self.resumeCompletions = [NSMutableArray array];
    if (completion) [self.resumeCompletions addObject:[completion copy]];
    self.sessionRestorePending = YES;
    if (self.resumeLoopRunning) return;

    [self stopTimers];
    [self closeSocketQuietly];
    self.resumeLoopRunning = YES;
    self.loggedIn = NO;
    self.resumeAttemptInFlight = NO;
    self.resumeAuthStrikes = 0;
    self.lastResumeAuthStrikeAt = nil;
    self.resumeRetryDelay = 1.0;
    self.resumePreferFreshHTML = (preferFreshHTML || self.csrfToken.length == 0);
    self.resumeGeneration += 1;
    NSInteger generation = self.resumeGeneration;
    [self notifyConnectionChanged];
    [self startResumeAttemptForGeneration:generation];
}

- (void)startResumeAttemptForGeneration:(NSInteger)generation {
    if (generation != self.resumeGeneration || !self.sessionRestorePending || !self.resumeLoopRunning) return;
    [self.sessionRetryTimer invalidate];
    self.sessionRetryTimer = nil;
    self.resumeAttemptInFlight = YES;
    if (self.csrfToken.length > 0 && !self.resumePreferFreshHTML) {
        [self postAction:@"get_initial_data" params:@{} notifyAuthFailure:NO completion:^(NSDictionary *response, NSError *error) {
            if (generation != self.resumeGeneration || !self.sessionRestorePending) return;
            self.resumeAttemptInFlight = NO;
            if (!error) {
                [self finishResumeSuccessWithResponse:response generation:generation];
                return;
            }
            if (error.code == ZCChatServiceErrorAuth) {
                self.resumePreferFreshHTML = YES;
                [self performFreshCSRFForGeneration:generation];
            } else if (error.code == ZCChatServiceErrorProtocol) {
                self.resumePreferFreshHTML = YES;
                [self scheduleSessionRetryForGeneration:generation];
            } else {
                [self scheduleSessionRetryForGeneration:generation];
            }
        }];
        return;
    }
    [self performFreshCSRFForGeneration:generation];
}

- (void)performFreshCSRFForGeneration:(NSInteger)generation {
    if (generation != self.resumeGeneration || !self.sessionRestorePending || !self.resumeLoopRunning) return;
    self.resumeAttemptInFlight = YES;
    NSDictionary *headers = @{@"Accept": @"text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"};
    [[ZCHTTPClient sharedClient] GET:kZChatBaseURL headers:headers completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        if (generation != self.resumeGeneration || !self.sessionRestorePending) return;
        self.resumeAttemptInFlight = NO;
        if (error) {
            [self scheduleSessionRetryForGeneration:generation];
            return;
        }
        // Cookie 失效时 GET / 会被 302 到 ZeroID 登录页；登录页里的 CSRF 不是站点 CSRF，
        // 继续拿它 POST 只会反复收到「安全校验失败」。这里直接判定会话过期。
        NSString *finalHost = [[response.URL host] lowercaseString];
        if (finalHost.length > 0 && ![finalHost isEqualToString:@"zchat.appdoge.cn"]) {
            ZCEventTrace(@"remote_resume_redirect_to_login");
            [self finishResumeWithConfirmedAuthError:ZCMakeError(ZCChatServiceErrorAuth, @"登录已过期，请重新登录")];
            return;
        }
        NSString *html = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        NSString *token = ZCExtractCSRFToken(html);
        if (token.length == 0) {
            // 可能是网关/验证页或网络异常页：不当作会话失效，退避后重试。
            [self scheduleSessionRetryForGeneration:generation];
            return;
        }
        self.csrfToken = token;
        self.csrfTokenUpdatedAt = [NSDate date];
        // 刚拿到的新鲜 CSRF 下一轮可直接用于快速 POST，不必反复下载 HTML。
        self.resumePreferFreshHTML = NO;
        self.resumeAttemptInFlight = YES;
        [self postAction:@"get_initial_data" params:@{} notifyAuthFailure:NO completion:^(NSDictionary *actionResponse, NSError *actionError) {
            if (generation != self.resumeGeneration || !self.sessionRestorePending) return;
            self.resumeAttemptInFlight = NO;
            if (!actionError) {
                [self finishResumeSuccessWithResponse:actionResponse generation:generation];
                return;
            }
            if (actionError.code == ZCChatServiceErrorAuth) {
                NSDate *now = [NSDate date];
                if (self.lastResumeAuthStrikeAt && [now timeIntervalSinceDate:self.lastResumeAuthStrikeAt] > 120.0) {
                    self.resumeAuthStrikes = 0;
                }
                self.lastResumeAuthStrikeAt = now;
                self.resumeAuthStrikes += 1;
                if (self.resumeAuthStrikes >= 2) {
                    [self finishResumeWithConfirmedAuthError:actionError];
                    return;
                }
                self.resumePreferFreshHTML = YES;
                [self scheduleSessionRetryForGeneration:generation];
            } else {
                if (actionError.code == ZCChatServiceErrorProtocol) self.resumePreferFreshHTML = YES;
                [self scheduleSessionRetryForGeneration:generation];
            }
        }];
    }];
}

- (void)scheduleSessionRetryForGeneration:(NSInteger)generation {
    if ([NSThread isMainThread] == NO) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self scheduleSessionRetryForGeneration:generation]; });
        return;
    }
    if (generation != self.resumeGeneration || !self.sessionRestorePending || !self.resumeLoopRunning) return;
    if (self.sessionRetryTimer) return;
    NSTimeInterval delay = self.resumeRetryDelay > 0 ? self.resumeRetryDelay : 1.0;
    delay = MIN(MAX(delay, 1.0), 20.0);
    self.resumeRetryDelay = MIN(delay * 2.0, 20.0);
    self.sessionRetryTimer = [NSTimer timerWithTimeInterval:delay
                                                     target:self
                                                   selector:@selector(sessionRetryTimerFired:)
                                                   userInfo:@{@"generation": @(generation)}
                                                    repeats:NO];
    ZCAddTimerToMainRunLoop(self.sessionRetryTimer);
}

- (void)sessionRetryTimerFired:(NSTimer *)timer {
    self.sessionRetryTimer = nil;
    NSInteger generation = [timer.userInfo[@"generation"] integerValue];
    if (generation != self.resumeGeneration || !self.sessionRestorePending || !self.resumeLoopRunning) return;
    [self startResumeAttemptForGeneration:generation];
}

- (void)finishResumeSuccessWithResponse:(NSDictionary *)response generation:(NSInteger)generation {
    if (generation != self.resumeGeneration || !self.sessionRestorePending) return;
    NSDictionary *initial = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
    if (!initial) {
        [self scheduleSessionRetryForGeneration:generation];
        return;
    }
    self.resumeLoopRunning = NO;
    self.sessionRestorePending = NO;
    self.resumeAttemptInFlight = NO;
    [self.sessionRetryTimer invalidate];
    self.sessionRetryTimer = nil;
    [self applyInitialData:initial];
    self.loggedIn = YES;
    self.cachedSessionAvailable = YES;
    ZCSession *session = [ZCSession sharedSession];
    [session saveOnlineUsername:self.currentUsername userID:self.currentUserID remember:[session onlineRemember]];
    [session saveOfficialCookies];
    [session setOnlineCSRFToken:self.csrfToken];
    if (self.csrfToken.length > 0) self.csrfTokenUpdatedAt = [NSDate date];
    self.lastCookieSaveAt = [NSDate timeIntervalSinceReferenceDate];
    [self startPolling];
    [self connectWebSocket];
    [self notifyConnectionChanged];
    NSArray *completions = [self.resumeCompletions copy];
    [self.resumeCompletions removeAllObjects];
    NSDictionary *userInfo = @{@"uid": self.currentUserID ?: @"", @"username": self.currentUsername ?: @""};
    for (id item in completions) {
        void (^block)(NSDictionary *, NSError *) = item;
        block(userInfo, nil);
    }
}

- (void)finishResumeWithConfirmedAuthError:(NSError *)error {
    self.resumeLoopRunning = NO;
    self.sessionRestorePending = NO;
    self.resumeAttemptInFlight = NO;
    [self.sessionRetryTimer invalidate];
    self.sessionRetryTimer = nil;
    NSArray *completions = [self.resumeCompletions copy];
    [self.resumeCompletions removeAllObjects];
    NSError *authError = error ?: ZCMakeError(ZCChatServiceErrorAuth, @"登录已过期，请重新登录");
    for (id item in completions) {
        void (^block)(NSDictionary *, NSError *) = item;
        block(nil, authError);
    }
    // 两次全新页面 CSRF + get_initial_data 均被服务端明确判定未登录，才确认会话真正失效。
    [self notifySessionExpiredWithMessage:authError.localizedDescription ?: @"登录已过期，请重新登录"];
}

- (void)logoutWithCompletion:(ZCErrorCompletion)completion {
    [self cancelSessionRestore];
    self.cachedSessionAvailable = NO;
    if (self.loggedIn && self.csrfToken.length > 0) {
        [self postAction:@"logout" params:@{} completion:nil];
    }
    [self stopTimers];
    [self closeSocketQuietly];
    self.loggedIn = NO;
    self.csrfToken = nil;
    self.csrfTokenUpdatedAt = nil;
    self.wsURLString = nil;
    self.wsToken = nil;
    self.activePeerID = nil;
    self.contacts = @[];
    self.lastPrivateMsgID = 0;
    self.lastGroupMsgID = 0;
    self.reconnectDelay = 1;
    self.failCount = 0;
    self.refreshGeneration += 1;
    self.refreshingToken = NO;
    [self.contactsByID removeAllObjects];
    [self.avatarsByUserID removeAllObjects];
    self.currentUserAvatar = nil;
    [self.unreadByPeer removeAllObjects];
    for (NSNumber *key in [self.ackTimers allKeys]) {
        [self.ackTimers[key] invalidate];
    }
    [self.ackTimers removeAllObjects];
    [self.seqPeerMap removeAllObjects];
    [self.pendingFrames removeAllObjects];
    [[ZCSession sharedSession] clearOfficialCookies];
    if (completion) {
        completion(nil);
    }
}

#pragma mark - Device management

- (void)listDevicesWithCompletion:(ZCDevicesCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"list_devices" params:@{} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        NSArray *devices = [data[@"devices"] isKindOfClass:[NSArray class]] ? data[@"devices"] : @[];
        NSMutableArray *result = [NSMutableArray arrayWithCapacity:devices.count];
        for (id raw in devices) {
            if (![raw isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            NSDictionary *item = (NSDictionary *)raw;
            NSString *label = ZCStringValue(item[@"label"]);
            NSString *deviceID = ZCStringValue(item[@"id"]);
            if (deviceID.length == 0) {
                deviceID = ZCStringValue(item[@"device_id"]);
            }
            if (deviceID.length == 0 && label.length == 0) {
                continue;
            }
            NSMutableDictionary *device = [NSMutableDictionary dictionaryWithDictionary:item];
            device[@"id"] = deviceID;
            device[@"label"] = label.length > 0 ? label : @"未命名设备";
            [result addObject:device];
        }
        if (completion) completion(result, nil);
    }];
}

- (void)kickDeviceWithID:(NSString *)deviceID
                 password:(NSString *)password
               completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (deviceID.length == 0 || password.length == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"设备或密码无效"));
        return;
    }
    [self postAction:@"kick_device"
              params:@{@"device_id": deviceID, @"password": password}
          completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        id kicked = data[@"kicked_current"];
        BOOL kickedCurrent = NO;
        if ([kicked isKindOfClass:[NSNumber class]]) {
            kickedCurrent = [kicked boolValue];
        } else {
            NSString *kickedString = [[ZCStringValue(kicked) lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            kickedCurrent = [kickedString isEqualToString:@"1"] || [kickedString isEqualToString:@"true"] || [kickedString isEqualToString:@"yes"];
        }
        if (kickedCurrent && self.loggedIn) {
            // 官方网页端跳转到 logout_url；原生端直接走本地退出流程即可。
            [self notifySessionExpiredWithMessage:@"当前设备已被下线，请重新登录"];
        }
        if (completion) completion(nil);
    }];
}

#pragma mark - Initial data & contacts

- (void)applyInitialData:(NSDictionary *)data {
    [self applyInitialData:data persistSnapshot:YES];
}

- (void)applyInitialData:(NSDictionary *)data persistSnapshot:(BOOL)persistSnapshot {
    ZCEventTrace(@"remote_applyInitialData_begin");
    if (![data isKindOfClass:[NSDictionary class]]) {
        ZCEventTrace(@"remote_applyInitialData_invalid");
        return;
    }
    NSString *uid = ZCStringValue(data[@"uid"]);
    NSString *username = ZCStringValue(data[@"username"]);
    if (uid.length > 0) {
        self.currentUserID = uid;
    }
    if (username.length > 0) {
        self.currentUsername = username;
    }
    NSString *officialUID = ZCStringValue(data[@"officialUid"]);
    if (officialUID.length == 0) {
        officialUID = @"2";
    }
    self.officialUserID = officialUID;
    NSString *officialName = ZCStringValue(data[@"officialName"]);
    self.officialUsername = officialName.length > 0 ? officialName : @"巨信ZChat";
    self.officialAvatar = ZCStringValue(data[@"officialAvatar"]);
    if (data[@"userAvatar"] != nil) {
        self.currentUserAvatar = ZCStringValue(data[@"userAvatar"]);
    }
    NSString *email = ZCStringValue(data[@"email"] ?: data[@"userEmail"]);
    if (email.length > 0) {
        self.currentUserEmail = email;
    }
    id invisibleRaw = data[@"invisible"] ?: data[@"isInvisible"];
    if (invisibleRaw != nil) {
        self.invisibleEnabled = [invisibleRaw boolValue];
    }
    id untilRaw = data[@"invisibleUntil"] ?: data[@"invisible_until"];
    if (untilRaw != nil && untilRaw != [NSNull null]) {
        if ([untilRaw isKindOfClass:[NSNumber class]]) {
            NSTimeInterval timestamp = [untilRaw doubleValue];
            if (timestamp > 100000000000.0) timestamp /= 1000.0;
            self.invisibleUntil = timestamp > 0 ? [NSDate dateWithTimeIntervalSince1970:timestamp] : nil;
        } else {
            self.invisibleUntil = ZCParseServerDate(ZCStringValue(untilRaw));
        }
    }
    id searchableRaw = data[@"searchable"] ?: data[@"allowSearch"] ?: data[@"allow_search"];
    self.accountSearchable = searchableRaw == nil ? YES : [searchableRaw boolValue];
    if (self.invisibleUntil && [self.invisibleUntil timeIntervalSinceNow] <= 0) {
        self.invisibleEnabled = NO;
        self.invisibleUntil = nil;
    }
    // Z积分与签到状态
    if (data[@"dogeBalance"] != nil) {
        self.zPointsBalance = [data[@"dogeBalance"] integerValue];
    }
    if (data[@"checkinToday"] != nil) {
        self.checkinToday = [data[@"checkinToday"] boolValue];
    }
    if (data[@"checkinStreak"] != nil) {
        self.checkinStreak = [data[@"checkinStreak"] integerValue];
    }
    if (data[@"checkinGain"] != nil) {
        self.checkinGain = [data[@"checkinGain"] integerValue];
    }
    [self applyAccountMutedFlag:[data[@"muted"] boolValue]
                      muteUntil:ZCStringValue(data[@"muteUntil"])
                     muteReason:ZCStringValue(data[@"muteReason"])];
    if (data[@"carePushes"] != nil) self.carePushCount = [data[@"carePushes"] integerValue];
    if (data[@"giftPending"] != nil) self.giftPending = [data[@"giftPending"] integerValue];
    if (data[@"giftClaimed"] != nil) self.giftClaimed = [data[@"giftClaimed"] integerValue];
    self.giftPoints = data[@"giftPoints"] != nil ? [data[@"giftPoints"] integerValue] : 50;
    if (self.giftPoints <= 0) self.giftPoints = 50;
    self.groupSearchableMap = [data[@"groupSearchable"] isKindOfClass:[NSDictionary class]] ? [data[@"groupSearchable"] mutableCopy] : [NSMutableDictionary dictionary];
    self.groupRecMap = [data[@"groupRec"] isKindOfClass:[NSDictionary class]] ? [data[@"groupRec"] mutableCopy] : [NSMutableDictionary dictionary];
    NSMutableArray *sites = [NSMutableArray array];
    for (id rawSite in ([data[@"discoverSites"] isKindOfClass:[NSArray class]] ? data[@"discoverSites"] : @[])) {
        if (![rawSite isKindOfClass:[NSDictionary class]]) continue;
        NSString *title = ZCStringValue(rawSite[@"title"]);
        NSString *url = ZCStringValue(rawSite[@"url"]);
        if (title.length > 0 && ([url hasPrefix:@"http://"] || [url hasPrefix:@"https://"])) {
            [sites addObject:@{@"title": title, @"url": url}];
        }
    }
    self.discoverSites = [sites copy];
    NSDictionary *actionPrice = [data[@"actionPrice"] isKindOfClass:[NSDictionary class]] ? data[@"actionPrice"] : nil;
    if (actionPrice[@"care"] != nil && [actionPrice[@"care"] integerValue] >= 0) {
        self.careExtendCost = [actionPrice[@"care"] integerValue];
    }
    self.pinnedChats = [data[@"pinnedChats"] isKindOfClass:[NSDictionary class]] ? [data[@"pinnedChats"] mutableCopy] : [NSMutableDictionary dictionary];
    self.mutedChats = [data[@"mutedChats"] isKindOfClass:[NSDictionary class]] ? [data[@"mutedChats"] mutableCopy] : [NSMutableDictionary dictionary];
    NSDictionary *groupAllowAllJoin = [data[@"groupAllowAllJoin"] isKindOfClass:[NSDictionary class]] ? data[@"groupAllowAllJoin"] : @{};
    NSDictionary *groupBanned = [data[@"groupBanned"] isKindOfClass:[NSDictionary class]] ? data[@"groupBanned"] : @{};
    // 站点公告
    NSDictionary *site = [data[@"site"] isKindOfClass:[NSDictionary class]] ? data[@"site"] : nil;
    if (site) {
        NSString *notice = ZCStringValue(site[@"notice"]);
        self.siteNotice = notice.length > 0 ? notice : nil;
    }
    [self.avatarsByUserID removeAllObjects];
    if (self.currentUserID.length > 0 && self.currentUserAvatar.length > 0) {
        self.avatarsByUserID[self.currentUserID] = self.currentUserAvatar;
    }
    if (!self.store || ![self.storeAccountKey isEqualToString:self.currentUserID ?: @""]) {
        self.store = [[ZCStore alloc] initWithAccountKey:self.currentUserID.length > 0 ? self.currentUserID : @"online"];
        self.storeAccountKey = self.currentUserID;
    }

    NSString *newWSURL = ZCStringValue(data[@"wsUrl"]);
    NSString *newWSToken = ZCStringValue(data[@"wsToken"]);
    BOOL wsChanged = NO;
    if (newWSURL.length > 0 && ![newWSURL isEqualToString:self.wsURLString]) {
        self.wsURLString = newWSURL;
        wsChanged = YES;
    }
    if (newWSToken.length > 0 && ![newWSToken isEqualToString:self.wsToken]) {
        self.wsToken = newWSToken;
        wsChanged = YES;
    }

    long long serverLastID = [data[@"initialLastPrivateMsgId"] longLongValue];
    if (serverLastID > self.lastPrivateMsgID) {
        self.lastPrivateMsgID = serverLastID;
    }
    long long serverLastGroupID = [data[@"initialLastGroupMsgId"] longLongValue];
    if (serverLastGroupID > self.lastGroupMsgID) {
        self.lastGroupMsgID = serverLastGroupID;
    }

    NSArray *friends = [data[@"friends"] isKindOfClass:[NSArray class]] ? data[@"friends"] : @[];
    NSDictionary *lastMsgs = [data[@"privateLastMsgs"] isKindOfClass:[NSDictionary class]] ? data[@"privateLastMsgs"] : @{};
    NSDictionary *lastTimes = [data[@"privateLastTimes"] isKindOfClass:[NSDictionary class]] ? data[@"privateLastTimes"] : @{};

    NSMutableDictionary *newContacts = [NSMutableDictionary dictionary];
    for (id rawFriend in friends) {
        if (![rawFriend isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        NSDictionary *friendDict = (NSDictionary *)rawFriend;
        NSString *friendID = ZCStringValue(friendDict[@"id"]);
        if (friendID.length == 0) {
            continue;
        }
        ZCContact *contact = self.contactsByID[friendID];
        if (!contact) {
            contact = [[ZCContact alloc] init];
            contact.userID = friendID;
            contact.online = NO;
        }
        contact.chatType = @"private";
        contact.username = ZCStringValue(friendDict[@"username"]);
        NSString *remark = ZCStringValue(friendDict[@"remark"]);
        contact.remark = remark;
        contact.displayName = remark.length > 0 ? remark : contact.username;
        contact.avatarPath = ZCStringValue(friendDict[@"avatar"]);
        contact.isFriend = YES;
        if (contact.avatarPath.length > 0) {
            self.avatarsByUserID[friendID] = contact.avatarPath;
        }

        NSString *serverPreview = [lastMsgs[friendID] isKindOfClass:[NSString class]] ? lastMsgs[friendID] : nil;
        if (serverPreview.length > 0) {
            contact.lastMessage = [serverPreview hasPrefix:@"{"] ? ZCPreviewTextForMessage(serverPreview, nil, NO) : serverPreview;
        }
        NSString *timeString = [lastTimes[friendID] isKindOfClass:[NSString class]] ? lastTimes[friendID] : nil;
        NSDate *serverTime = ZCParseServerDate(timeString);
        if (serverTime) {
            contact.lastTime = serverTime;
        }
        newContacts[friendID] = contact;
    }

    NSArray *groups = [data[@"myGroups"] isKindOfClass:[NSArray class]] ? data[@"myGroups"] : @[];
    NSDictionary *groupLastMsgs = [data[@"groupLastMsgs"] isKindOfClass:[NSDictionary class]] ? data[@"groupLastMsgs"] : @{};
    NSDictionary *groupLastTimes = [data[@"groupLastTimes"] isKindOfClass:[NSDictionary class]] ? data[@"groupLastTimes"] : @{};
    for (id rawGroup in groups) {
        if (![rawGroup isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        NSDictionary *groupDict = (NSDictionary *)rawGroup;
        NSString *groupID = ZCStringValue(groupDict[@"id"]);
        if (groupID.length == 0) {
            continue;
        }
        NSString *key = ZCGroupChatKey(groupID);
        ZCContact *contact = self.contactsByID[key];
        if (!contact) {
            contact = [[ZCContact alloc] init];
            contact.userID = key;
            contact.online = NO;
        }
        contact.chatType = @"group";
        contact.username = ZCStringValue(groupDict[@"group_name"]);
        contact.displayName = contact.username;
        contact.avatarPath = ZCStringValue(groupDict[@"avatar"]);
        contact.isMember = YES;
        NSString *role = ZCStringValue(groupDict[@"role"]);
        contact.role = role.length > 0 ? role : @"member";
        contact.memberCount = [groupDict[@"member_count"] integerValue];
        contact.announcement = ZCStringValue(groupDict[@"announcement"]);
        contact.banned = [groupDict[@"banned"] boolValue] || [groupBanned[groupID] boolValue];
        contact.allowAllJoin = [groupDict[@"allow_all_join"] boolValue] || [groupAllowAllJoin[groupID] boolValue];

        NSString *serverPreview = [groupLastMsgs[groupID] isKindOfClass:[NSString class]] ? groupLastMsgs[groupID] : nil;
        if (serverPreview.length > 0) {
            contact.lastMessage = [serverPreview hasPrefix:@"{"] ? ZCPreviewTextForMessage(serverPreview, nil, NO) : serverPreview;
        }
        NSString *timeString = [groupLastTimes[groupID] isKindOfClass:[NSString class]] ? groupLastTimes[groupID] : nil;
        NSDate *serverTime = ZCParseServerDate(timeString);
        if (serverTime) {
            contact.lastTime = serverTime;
        }
        newContacts[key] = contact;
    }

    NSDictionary *membersMap = [data[@"groupMembersMap"] isKindOfClass:[NSDictionary class]] ? data[@"groupMembersMap"] : nil;
    if (membersMap) {
        for (id gid in membersMap) {
            id rawMembers = membersMap[gid];
            if (![rawMembers isKindOfClass:[NSArray class]]) {
                continue;
            }
            for (id rawMember in rawMembers) {
                if (![rawMember isKindOfClass:[NSDictionary class]]) {
                    continue;
                }
                NSDictionary *member = (NSDictionary *)rawMember;
                NSString *memberID = ZCStringValue(member[@"user_id"]);
                if (memberID.length == 0) {
                    memberID = ZCStringValue(member[@"id"]);
                }
                NSDictionary *userInfo = [member[@"user_info"] isKindOfClass:[NSDictionary class]] ? member[@"user_info"] : nil;
                NSString *avatar = userInfo ? ZCStringValue(userInfo[@"avatar"]) : ZCStringValue(member[@"avatar"]);
                if (memberID.length > 0 && avatar.length > 0) {
                    self.avatarsByUserID[memberID] = avatar;
                }
            }
        }
    }

    [self.unreadByPeer removeAllObjects];
    id unreadRaw = data[@"unreadCounts"];
    if ([unreadRaw isKindOfClass:[NSDictionary class]]) {
        NSDictionary *unreadDict = (NSDictionary *)unreadRaw;
        for (id key in unreadDict) {
            NSString *keyString = ZCStringValue(key);
            NSString *peerID = keyString;
            if ([peerID hasPrefix:@"private_"]) {
                peerID = [peerID substringFromIndex:8];
            } else if ([peerID hasPrefix:@"group_"]) {
                // Keep the group_ prefix for group conversations.
            } else if (!ZCIsDigits(peerID)) {
                continue;
            }
            NSInteger count = [unreadDict[key] integerValue];
            if (count > 0) {
                self.unreadByPeer[peerID] = @(count);
            }
        }
    }

    self.contactsByID = newContacts;
    for (ZCContact *contact in [self.contactsByID allValues]) {
        [self applyPinMuteMapsToContact:contact];
        ZCMessage *localLast = [self.store lastMessageForPeer:contact.userID];
        if (localLast) {
            if (!contact.lastTime || [localLast.createdAt compare:contact.lastTime] != NSOrderedAscending) {
                contact.lastMessage = [self previewForLastMessage:localLast peerID:contact.userID];
                contact.lastTime = localLast.createdAt;
            }
        }
        contact.unreadCount = [self.unreadByPeer[contact.userID] integerValue];
    }
    [self sortContactsAndNotify:YES];

    if (wsChanged) {
        [self closeSocketQuietly];
    }
    if (self.loggedIn && self.socket == nil) {
        [self connectWebSocket];
    }
    if (persistSnapshot) {
        // 在线权威数据已应用，旧的离线快照读取任务不得再覆盖回来。
        self.offlineSnapshotGeneration += 1;
        [self scheduleSaveOfflineSnapshotWithData:data];
    }
    ZCEventTrace(@"remote_applyInitialData_end");
}

- (void)fetchContactsWithCompletion:(ZCContactsCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"get_initial_data" params:@{} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = response[@"data"];
        if (![data isKindOfClass:[NSDictionary class]]) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, @"服务器返回数据异常"));
            return;
        }
        [self applyInitialData:data];
        [[ZCSession sharedSession] saveOnlineUsername:self.currentUsername userID:self.currentUserID remember:[[ZCSession sharedSession] onlineRemember]];
        [[ZCSession sharedSession] saveOfficialCookies];
        [self refreshOnlineStatusWithCompletion:^(NSError *onlineError) {
            if (completion) completion([self.contacts copy], nil);
        }];
    }];
}

- (void)refreshOnlineStatusWithCompletion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (self.contacts.count == 0) {
        if (completion) completion(nil);
        return;
    }
    if (self.onlineRequestInFlight) {
        if (completion) completion(nil);
        return;
    }
    self.onlineRequestInFlight = YES;
    NSMutableArray *ids = [NSMutableArray arrayWithCapacity:self.contacts.count];
    for (ZCContact *contact in self.contacts) {
        if (contact.userID.length > 0 && !ZCIsGroupChatKey(contact.userID)) {
            [ids addObject:contact.userID];
        }
    }
    if (ids.count == 0) {
        self.onlineRequestInFlight = NO;
        if (completion) completion(nil);
        return;
    }
    [self postAction:@"get_online_status" params:@{@"user_ids": [ids componentsJoinedByString:@","]} notifyAuthFailure:NO completion:^(NSDictionary *response, NSError *error) {
        self.onlineRequestInFlight = NO;
        ZCEventTrace(error ? @"remote_online_error" : @"remote_online_done");
        if (error) {
            if (error.code == ZCChatServiceErrorAuth && self.loggedIn) {
                [self confirmSessionStillValidWithCompletion:^(BOOL valid) {
                    if (!valid && self.loggedIn && !self.sessionRestorePending) {
                        [self startSessionReauthenticationWithMessage:error.localizedDescription];
                    }
                }];
            }
            if (completion) completion(error);
            return;
        }
        NSDictionary *data = response[@"data"];
        NSDictionary *statuses = [data isKindOfClass:[NSDictionary class]] && [data[@"statuses"] isKindOfClass:[NSDictionary class]] ? data[@"statuses"] : nil;
        if ([statuses isKindOfClass:[NSDictionary class]]) {
            BOOL onlineStatusChanged = NO;
            for (id key in statuses) {
                NSString *uid = ZCStringValue(key);
                ZCContact *contact = self.contactsByID[uid];
                NSDictionary *status = [statuses[key] isKindOfClass:[NSDictionary class]] ? statuses[key] : nil;
                if (!contact || !status) {
                    continue;
                }
                BOOL invisible = [status[@"invisible"] isKindOfClass:[NSNumber class]] ? [status[@"invisible"] boolValue] : NO;
                BOOL newOnline = [status[@"online"] boolValue] && !invisible;
                if (contact.online != newOnline) {
                    onlineStatusChanged = YES;
                }
                contact.online = newOnline;
                NSString *lastActiveString = ZCStringValue(status[@"last_active"]);
                NSDate *lastActive = ZCParseServerDate(lastActiveString);
                if (lastActive) {
                    contact.lastActive = lastActive;
                }
            }
            // 每 60s 的在线状态轮询只有在好友上下线变化时才广播刷表，减少列表无意义的 reloadData 抖动。
            if (onlineStatusChanged) {
                [self notifyContactsChanged];
            }
        }
        if (completion) completion(nil);
    }];
}

#pragma mark - Messages

- (NSArray *)messagesForPeer:(NSString *)peerID {
    return [self.store messagesForPeer:peerID];
}

- (void)fetchMessagesWithPeer:(NSString *)peerID
                     beforeID:(NSString *)beforeID
                     markRead:(BOOL)markRead
                   completion:(ZCMessagesCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (peerID.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"联系人不存在"));
        return;
    }
    BOOL isGroup = ZCIsGroupChatKey(peerID);
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    if (isGroup) {
        NSString *groupID = ZCChatIDFromKey(peerID);
        if (groupID.length == 0) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"群聊不存在"));
            return;
        }
        params[@"group_id"] = @([groupID longLongValue]);
    } else {
        params[@"friend_id"] = peerID;
    }
    if (beforeID.length > 0) {
        params[@"last_id"] = beforeID;
        params[@"direction"] = @"before";
    } else if (markRead) {
        params[@"mark_read"] = @"1";
    }
    NSString *action = isGroup ? @"get_group_msgs" : @"get_private_msgs";
    [self postAction:action params:params completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        id rawMessages = response[@"data"];
        NSArray *rawList = [rawMessages isKindOfClass:[NSArray class]] ? rawMessages : @[];
        long long maxID = isGroup ? self.lastGroupMsgID : self.lastPrivateMsgID;
        NSMutableArray *parsedMessages = [NSMutableArray arrayWithCapacity:rawList.count];
        for (id rawMessage in rawList) {
            if (![rawMessage isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            ZCMessage *message = [self messageFromOfficialDictionary:rawMessage];
            if (isGroup) {
                message.toID = peerID;
            }
            if (message.fromID.length == 0 && message.toID.length == 0) {
                continue;
            }
            [parsedMessages addObject:message];
            if (ZCIsDigits(message.messageID)) {
                long long mid = [message.messageID longLongValue];
                if (mid > maxID) {
                    maxID = mid;
                }
            }
        }
        [self.store upsertMessages:parsedMessages forPeer:peerID];
        if (isGroup) {
            self.lastGroupMsgID = maxID;
        } else {
            self.lastPrivateMsgID = maxID;
        }
        ZCContact *contact = self.contactsByID[peerID];
        if (contact) {
            if (beforeID.length == 0) {
                // The latest page is authoritative for anything local didn't have yet.
                for (ZCMessage *message in parsedMessages) {
                    [self updateContact:contact withMessage:message];
                }
                [self refreshContactPreview:contact];
            }
            if (markRead) {
                self.unreadByPeer[peerID] = @0;
                contact.unreadCount = 0;
            }
        }
        [self sortContactsAndNotify:YES];
        [self notifyMessagesChangedForPeer:peerID];
        if (completion) {
            completion([self.store messagesForPeer:peerID], nil);
        }
    }];
}

- (void)sendText:(NSString *)text toPeer:(NSString *)peerID completion:(ZCSendCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSError *blockError = [self sendBlockErrorForPeer:peerID];
    if (blockError) {
        if (completion) completion(nil, blockError);
        return;
    }
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"消息内容不能为空"));
        return;
    }
    if (text.length > 4000) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"消息内容过长"));
        return;
    }
    ZCContact *contact = [self ensureContactForPeerIfOfficial:peerID];
    if (!contact) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"联系人不存在"));
        return;
    }
    self.seqCounter += 1;
    NSInteger seq = self.seqCounter;
    self.seqPeerMap[@(seq)] = peerID;

    ZCMessage *optimistic = [[ZCMessage alloc] init];
    optimistic.messageID = [NSString stringWithFormat:@"local-%ld", (long)seq];
    optimistic.clientSeq = seq;
    optimistic.fromID = self.currentUserID;
    optimistic.toID = peerID;
    optimistic.senderName = self.currentUsername;
    optimistic.senderAvatar = self.currentUserAvatar;
    optimistic.text = text;
    optimistic.msgType = @"text";
    optimistic.createdAt = [NSDate date];
    optimistic.pending = YES;
    optimistic.failed = NO;
    [self.store upsertMessage:optimistic forPeer:peerID];
    [self updateContact:contact withMessage:optimistic];
    [self sortContactsAndNotify:YES];
    [self notifyMessagesChangedForPeer:peerID];

    NSDictionary *frame = nil;
    if (ZCIsGroupChatKey(peerID)) {
        NSString *groupID = ZCChatIDFromKey(peerID);
        frame = @{
            @"type": @"send_group",
            @"group_id": @([groupID longLongValue]),
            @"msg_type": @"text",
            @"content": text,
            @"client_seq": @(seq)
        };
    } else {
        id receiverValue = ZCIsDigits(peerID) ? @([peerID longLongValue]) : peerID;
        frame = @{
            @"type": @"send_private",
            @"receiver_id": receiverValue,
            @"msg_type": @"text",
            @"content": text,
            @"client_seq": @(seq)
        };
    }
    [self sendWebSocketFrameOrQueue:frame];
    if (completion) {
        completion(optimistic, nil);
    }
}

- (void)sendWebSocketFrameOrQueue:(NSDictionary *)frame {
    NSString *json = ZCJSONStringFromDictionary(frame);
    if (json.length == 0) {
        return;
    }
    BOOL sent = NO;
    if (self.socket.isOpen) {
        sent = [self.socket sendText:json];
    }
    if (sent) {
        [self startAckTimerForFrameDictionary:frame];
    } else {
        // 仍在本地排队（未真正发出）时不启动 ack 超时，避免还没重连成功就先被判“发送失败”、随后重连又把消息发出去。
        [self.pendingFrames addObject:json];
        if (self.pendingFrames.count > 200) {
            NSString *evicted = self.pendingFrames[0];
            [self.pendingFrames removeObjectAtIndex:0];
            NSDictionary *evictedDict = ZCJSONDictionaryFromData([evicted dataUsingEncoding:NSUTF8StringEncoding]);
            NSInteger evictedSeq = [evictedDict[@"client_seq"] integerValue];
            if (evictedSeq > 0) {
                [self failPendingMessageForSeq:evictedSeq];
            }
        }
        if (self.socket == nil) {
            [self connectWebSocket];
        }
    }
}

- (void)sendImageData:(NSData *)jpegData
            localPath:(NSString *)localPath
               toPeer:(NSString *)peerID
           completion:(ZCSendCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    NSError *blockError = [self sendBlockErrorForPeer:peerID];
    if (blockError) {
        if (completion) completion(nil, blockError);
        return;
    }
    if (jpegData.length == 0 || localPath.length == 0) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"图片数据无效"));
        }
        return;
    }
    ZCContact *contact = [self ensureContactForPeerIfOfficial:peerID];
    if (!contact) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"联系人不存在"));
        }
        return;
    }
    BOOL isGroup = ZCIsGroupChatKey(peerID);
    self.seqCounter += 1;
    NSInteger seq = self.seqCounter;
    self.seqPeerMap[@(seq)] = peerID;

    ZCMessage *optimistic = [[ZCMessage alloc] init];
    optimistic.messageID = [NSString stringWithFormat:@"local-%ld", (long)seq];
    optimistic.clientSeq = seq;
    optimistic.fromID = self.currentUserID;
    optimistic.toID = peerID;
    optimistic.senderName = self.currentUsername;
    optimistic.senderAvatar = self.currentUserAvatar;
    optimistic.text = localPath;
    optimistic.msgType = @"image";
    optimistic.createdAt = [NSDate date];
    optimistic.pending = YES;
    optimistic.failed = NO;
    [self.store upsertMessage:optimistic forPeer:peerID];
    [self updateContact:contact withMessage:optimistic];
    [self sortContactsAndNotify:YES];
    [self notifyMessagesChangedForPeer:peerID];

    NSString *dataURL = [@"data:image/jpeg;base64," stringByAppendingString:ZCBase64Encode(jpegData)];
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    params[@"image_data"] = dataURL;
    NSString *action = nil;
    if (isGroup) {
        action = @"upload_group_image";
        params[@"group_id"] = @([ZCChatIDFromKey(peerID) longLongValue]);
    } else {
        action = @"upload_private_image";
        params[@"receiver_id"] = ZCIsDigits(peerID) ? @([peerID longLongValue]) : peerID;
    }
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [self postAction:action params:params completion:^(NSDictionary *response, NSError *uploadError) {
        ZCRemoteService *strongSelf = [weakSelf object];
        if (!strongSelf) {
            return;
        }
        ZCMessage *stored = [strongSelf.store messageForPeer:peerID clientSeq:seq];
        if (uploadError || !response) {
            if (stored) {
                stored.pending = NO;
                stored.failed = YES;
                [strongSelf.store upsertMessage:stored forPeer:peerID];
                [strongSelf notifyMessagesChangedForPeer:peerID];
                [strongSelf notifyContactsChanged];
            }
            if (completion) {
                completion(nil, uploadError ?: ZCMakeError(ZCChatServiceErrorServer, @"图片上传失败"));
            }
            return;
        }
        NSDictionary *data = response[@"data"];
        NSString *url = [data isKindOfClass:[NSDictionary class]] ? ZCStringValue(data[@"url"]) : @"";
        if (url.length == 0) {
            if (stored) {
                stored.pending = NO;
                stored.failed = YES;
                [strongSelf.store upsertMessage:stored forPeer:peerID];
                [strongSelf notifyMessagesChangedForPeer:peerID];
            }
            if (completion) {
                completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, @"图片上传结果异常"));
            }
            return;
        }
        if (stored) {
            stored.text = url;
            stored.pending = YES;
            stored.failed = NO;
            [strongSelf.store upsertMessage:stored forPeer:peerID];
        } else {
            stored = optimistic;
            stored.text = url;
        }
        ZCContact *currentContact = strongSelf.contactsByID[peerID];
        if (currentContact) {
            [strongSelf updateContact:currentContact withMessage:stored];
        }
        [strongSelf sortContactsAndNotify:YES];
        [strongSelf notifyMessagesChangedForPeer:peerID];


        NSDictionary *frame = nil;
        if (isGroup) {
            frame = @{
                @"type": @"send_group",
                @"group_id": @([ZCChatIDFromKey(peerID) longLongValue]),
                @"msg_type": @"image",
                @"content": url,
                @"client_seq": @(seq)
            };
        } else {
            id receiverValue = ZCIsDigits(peerID) ? @([peerID longLongValue]) : peerID;
            frame = @{
                @"type": @"send_private",
                @"receiver_id": receiverValue,
                @"msg_type": @"image",
                @"content": url,
                @"client_seq": @(seq)
            };
        }
        [strongSelf sendWebSocketFrameOrQueue:frame];
        if (completion) {
            completion(stored, nil);
        }
    }];
}

- (void)sendVoiceData:(NSData *)audioData
            localPath:(NSString *)localPath
             duration:(NSInteger)duration
               toPeer:(NSString *)peerID
           completion:(ZCSendCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSError *blockError = [self sendBlockErrorForPeer:peerID];
    if (blockError) {
        if (completion) completion(nil, blockError);
        return;
    }
    if (audioData.length == 0 || localPath.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"语音数据无效"));
        return;
    }
    if (audioData.length > 1024 * 1024) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"语音太大，请缩短后重试"));
        return;
    }
    ZCContact *contact = [self ensureContactForPeerIfOfficial:peerID];
    if (!contact) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"联系人不存在"));
        return;
    }
    duration = MAX(1, MIN(15, duration));
    BOOL isGroup = ZCIsGroupChatKey(peerID);
    self.seqCounter += 1;
    NSInteger seq = self.seqCounter;
    self.seqPeerMap[@(seq)] = peerID;

    ZCMessage *optimistic = [[ZCMessage alloc] init];
    optimistic.messageID = [NSString stringWithFormat:@"local-%ld", (long)seq];
    optimistic.clientSeq = seq;
    optimistic.fromID = self.currentUserID;
    optimistic.toID = peerID;
    optimistic.senderName = self.currentUsername;
    optimistic.senderAvatar = self.currentUserAvatar;
    optimistic.text = ZCJSONStringFromDictionary(@{@"url": localPath, @"duration": @(duration)});
    optimistic.msgType = @"voice";
    optimistic.createdAt = [NSDate date];
    optimistic.pending = YES;
    [self.store upsertMessage:optimistic forPeer:peerID];
    [self updateContact:contact withMessage:optimistic];
    [self sortContactsAndNotify:YES];
    [self notifyMessagesChangedForPeer:peerID];

    NSMutableDictionary *params = [NSMutableDictionary dictionaryWithObject:@(duration) forKey:@"duration"];
    NSString *action = nil;
    if (isGroup) {
        action = @"upload_group_voice";
        params[@"group_id"] = @([ZCChatIDFromKey(peerID) longLongValue]);
    } else {
        action = @"upload_private_voice";
        params[@"receiver_id"] = ZCIsDigits(peerID) ? @([peerID longLongValue]) : peerID;
    }
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [self postMultipartAction:action
                       params:params
                    fileField:@"audio_file"
                     fileName:@"voice.m4a"
                     mimeType:@"audio/mp4"
                     fileData:audioData
                   completion:^(NSDictionary *response, NSError *uploadError) {
        ZCRemoteService *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        ZCMessage *stored = [strongSelf.store messageForPeer:peerID clientSeq:seq];
        NSDictionary *data = [response isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        NSString *url = [data isKindOfClass:[NSDictionary class]] ? ZCStringValue(data[@"url"]) : @"";
        if (uploadError || url.length == 0) {
            if (stored) {
                stored.pending = NO;
                stored.failed = YES;
                [strongSelf.store upsertMessage:stored forPeer:peerID];
                [strongSelf notifyMessagesChangedForPeer:peerID];
                [strongSelf notifyContactsChanged];
            }
            if (completion) completion(nil, uploadError ?: ZCMakeError(ZCChatServiceErrorProtocol, @"语音上传结果异常"));
            return;
        }
        NSString *content = ZCJSONStringFromDictionary(@{@"url": url, @"duration": @(duration)});
        if (stored) {
            stored.text = content;
            stored.pending = YES;
            stored.failed = NO;
            [strongSelf.store upsertMessage:stored forPeer:peerID];
        } else {
            stored = optimistic;
            stored.text = content;
        }
        ZCContact *currentContact = strongSelf.contactsByID[peerID];
        if (currentContact) [strongSelf updateContact:currentContact withMessage:stored];
        [strongSelf sortContactsAndNotify:YES];
        [strongSelf notifyMessagesChangedForPeer:peerID];

        NSDictionary *frame = nil;
        if (isGroup) {
            frame = @{@"type": @"send_group", @"group_id": @([ZCChatIDFromKey(peerID) longLongValue]),
                      @"msg_type": @"voice", @"content": content, @"client_seq": @(seq)};
        } else {
            id receiverValue = ZCIsDigits(peerID) ? @([peerID longLongValue]) : peerID;
            frame = @{@"type": @"send_private", @"receiver_id": receiverValue,
                      @"msg_type": @"voice", @"content": content, @"client_seq": @(seq)};
        }
        [strongSelf sendWebSocketFrameOrQueue:frame];
        if (completion) completion(stored, nil);
    }];
}

- (void)fetchAppDogeAppsWithKeyword:(NSString *)keyword completion:(ZCAppDogeAppsCompletion)completion {
    NSString *query = ZCFormEncodeParameters(@{@"q": [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @""});
    NSString *url = [@"https://appdoge.cn/api/public.php" stringByAppendingString:query.length > 0 ? [@"?" stringByAppendingString:query] : @""];
    [[ZCHTTPClient sharedClient] GET:url headers:@{@"Accept": @"application/json"} completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *json = ZCJSONDictionaryFromData(data);
        if (response.statusCode < 200 || response.statusCode >= 300 || ![json[@"ok"] boolValue]) {
            id rawError = [json isKindOfClass:[NSDictionary class]] ? json[@"error"] : nil;
            NSString *message = [rawError isKindOfClass:[NSDictionary class]] ? ZCStringValue(rawError[@"message"]) : ZCStringValue(rawError);
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorServer, message.length > 0 ? message : @"AppDoge 软件列表加载失败"));
            return;
        }
        NSArray *rawApps = [json[@"apps"] isKindOfClass:[NSArray class]] ? json[@"apps"] : @[];
        NSMutableArray *apps = [NSMutableArray arrayWithCapacity:rawApps.count];
        for (id rawApp in rawApps) {
            if ([rawApp isKindOfClass:[NSDictionary class]]) [apps addObject:rawApp];
        }
        if (completion) completion([apps copy], nil);
    }];
}

- (void)sendAppDogeApp:(NSDictionary *)app toPeer:(NSString *)peerID completion:(ZCSendCompletion)completion {
    NSInteger appID = [app[@"id"] integerValue];
    NSString *name = [ZCStringValue(app[@"name"]) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (appID <= 0 || name.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"软件信息不完整"));
        return;
    }
    NSString *iconURL = ZCStringValue(app[@"icon_url"]);
    NSString *downloadPage = ZCStringValue(app[@"download_page"]);
    if (![iconURL hasPrefix:@"http://"] && ![iconURL hasPrefix:@"https://"]) iconURL = @"";
    if (![downloadPage hasPrefix:@"http://"] && ![downloadPage hasPrefix:@"https://"]) downloadPage = @"";
    NSDictionary *card = @{@"__zchat_app_card": @1,
                           @"id": @(appID),
                           @"name": [name substringToIndex:MIN(120, name.length)],
                           @"icon_url": iconURL,
                           @"version": [ZCStringValue(app[@"version"]) substringToIndex:MIN(40, ZCStringValue(app[@"version"]).length)],
                           @"size_text": [ZCStringValue(app[@"size_text"]) substringToIndex:MIN(40, ZCStringValue(app[@"size_text"]).length)],
                           @"downloads": @(MAX(0, [app[@"downloads"] integerValue])),
                           @"download_page": downloadPage,
                           @"updated_at": [ZCStringValue(app[@"updated_at"]) substringToIndex:MIN(32, ZCStringValue(app[@"updated_at"]).length)]};
    NSString *content = ZCJSONStringFromDictionary(card);
    if (content.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, @"软件卡片编码失败"));
        return;
    }
    [self sendText:content toPeer:peerID completion:completion];
}

- (void)uploadAvatarData:(NSData *)jpegData
               localPath:(NSString *)localPath
              completion:(ZCAvatarCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    if (jpegData.length == 0 || localPath.length == 0) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"头像数据无效"));
        }
        return;
    }
    [self uploadAvatarAction:@"upload_avatar" groupID:nil jpegData:jpegData localPath:localPath completion:completion];
}

- (void)uploadGroupAvatarData:(NSData *)jpegData
                      groupID:(NSString *)groupID
                    localPath:(NSString *)localPath
                   completion:(ZCAvatarCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    if (jpegData.length == 0 || localPath.length == 0 || groupID.length == 0) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"头像数据无效"));
        }
        return;
    }
    if (!self.contactsByID[ZCGroupChatKey(groupID)]) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"群聊不存在"));
        }
        return;
    }
    [self uploadAvatarAction:@"upload_group_avatar" groupID:groupID jpegData:jpegData localPath:localPath completion:completion];
}

- (void)uploadAvatarAction:(NSString *)action
                   groupID:(NSString *)groupID
                  jpegData:(NSData *)jpegData
                 localPath:(NSString *)localPath
                completion:(ZCAvatarCompletion)completion {
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    params[@"action"] = action ?: @"";
    if (self.csrfToken.length > 0) {
        params[@"csrf_token"] = self.csrfToken;
    }
    if (groupID.length > 0) {
        params[@"group_id"] = groupID;
    }
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [[ZCHTTPClient sharedClient] POSTMultipart:kZChatBaseURL
                                    parameters:params
                                     fileField:@"avatar"
                                      fileName:@"avatar.jpg"
                                      mimeType:@"image/jpeg"
                                      fileData:jpegData
                                       headers:[self actionHeaders]
                                    completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        ZCRemoteService *strongSelf = [weakSelf object];
        if (!strongSelf) {
            return;
        }
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        if (response.statusCode >= 500) {
            if (completion) {
                completion(nil, ZCMakeError(ZCChatServiceErrorServer, [NSString stringWithFormat:@"服务器错误（%ld）", (long)response.statusCode]));
            }
            return;
        }
        NSDictionary *json = ZCJSONDictionaryFromData(data);
        if (!json) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, @"服务器返回数据异常"));
            return;
        }
        id successValue = json[@"success"];
        BOOL ok = NO;
        if ([successValue isKindOfClass:[NSNumber class]]) {
            ok = [successValue boolValue];
        } else if ([successValue isKindOfClass:[NSString class]]) {
            ok = [successValue boolValue] || [[successValue lowercaseString] isEqualToString:@"true"];
        }
        if (!ok) {
            NSString *message = ZCStringValue(json[@"msg"]);
            if (ZCIsCSRFErrorMessage(message) || ZCIsAuthErrorMessage(message)) {
                if (strongSelf.loggedIn && !strongSelf.sessionRestorePending) {
                    [strongSelf startSessionReauthenticationWithMessage:message];
                }
                if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, message.length > 0 ? message : @"登录已过期，请重新登录"));
                return;
            }
            if (completion) {
                completion(nil, ZCMakeError(ZCChatServiceErrorServer, message.length > 0 ? message : @"头像上传失败"));
            }
            return;
        }
        NSDictionary *responseData = [json[@"data"] isKindOfClass:[NSDictionary class]] ? json[@"data"] : nil;
        NSString *avatarURL = responseData ? ZCStringValue(responseData[@"avatar_url"]) : @"";
        NSString *resultPath = avatarURL.length > 0 ? avatarURL : localPath;
        if (groupID.length > 0) {
            NSString *key = ZCGroupChatKey(groupID);
            ZCContact *contact = strongSelf.contactsByID[key];
            if (contact) {
                contact.avatarPath = resultPath;
            }
            [strongSelf notifyContactsChanged];
            [strongSelf notifyMessagesChangedForPeer:key];
        } else {
            strongSelf.currentUserAvatar = resultPath;
            if (strongSelf.currentUserID.length > 0) {
                strongSelf.avatarsByUserID[strongSelf.currentUserID] = resultPath;
            }
            [strongSelf notifyContactsChanged];
            [strongSelf notifyMessagesChangedForPeer:nil];
        }
        if (completion) {
            completion(resultPath, nil);
        }
    }];
}

- (ZCContact *)contactFromUserDictionary:(NSDictionary *)dict {
    NSString *userID = ZCStringValue(dict[@"id"]);
    if (userID.length == 0) {
        return nil;
    }
    ZCContact *existing = self.contactsByID[userID];
    ZCContact *contact = [[ZCContact alloc] init];
    contact.userID = userID;
    contact.chatType = @"private";
    contact.username = ZCStringValue(dict[@"username"]);
    NSString *remark = ZCStringValue(dict[@"remark"]);
    if (dict[@"remark"] == nil && existing) {
        remark = existing.remark ?: @"";
    }
    contact.remark = remark;
    contact.displayName = remark.length > 0 ? remark : contact.username;
    contact.avatarPath = ZCStringValue(dict[@"avatar"]);
    if (dict[@"is_friend"] != nil) {
        contact.isFriend = [ZCStringValue(dict[@"is_friend"]) boolValue];
    } else if (existing) {
        contact.isFriend = existing.isFriend;
    }
    contact.online = [ZCStringValue(dict[@"online"]) boolValue];
    return contact;
}

- (ZCContact *)contactFromGroupDictionary:(NSDictionary *)dict {
    NSString *groupID = ZCStringValue(dict[@"id"]);
    if (groupID.length == 0) {
        return nil;
    }
    NSString *key = ZCGroupChatKey(groupID);
    ZCContact *existing = self.contactsByID[key];
    ZCContact *contact = [[ZCContact alloc] init];
    contact.userID = key;
    contact.chatType = @"group";
    contact.username = ZCStringValue(dict[@"group_name"]);
    contact.displayName = contact.username;
    contact.avatarPath = ZCStringValue(dict[@"avatar"]);
    if (dict[@"is_member"] != nil) {
        contact.isMember = [ZCStringValue(dict[@"is_member"]) boolValue];
    } else if (existing) {
        contact.isMember = existing.isMember;
    }
    NSString *role = ZCStringValue(dict[@"role"]);
    if (role.length == 0 && existing) role = existing.role;
    contact.role = role.length > 0 ? role : @"member";
    if (dict[@"member_count"] != nil) {
        contact.memberCount = [dict[@"member_count"] integerValue];
    } else if (existing) {
        contact.memberCount = existing.memberCount;
    }
    if (dict[@"announcement"] != nil) {
        contact.announcement = ZCStringValue(dict[@"announcement"]);
    } else if (existing) {
        contact.announcement = existing.announcement;
    }
    contact.banned = dict[@"banned"] != nil ? [dict[@"banned"] boolValue] : existing.banned;
    contact.allowAllJoin = dict[@"allow_all_join"] != nil ? [dict[@"allow_all_join"] boolValue] : existing.allowAllJoin;
    return contact;
}

- (void)searchWithKeyword:(NSString *)keyword completion:(ZCSearchCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (completion) completion(@[], @[], nil);
        return;
    }
    [self postAction:@"global_search" params:@{@"keyword": trimmed} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSArray *rawUsers = [data[@"users"] isKindOfClass:[NSArray class]] ? data[@"users"] : @[];
        NSArray *rawGroups = [data[@"groups"] isKindOfClass:[NSArray class]] ? data[@"groups"] : @[];
        NSMutableArray *users = [NSMutableArray array];
        for (id raw in rawUsers) {
            if ([raw isKindOfClass:[NSDictionary class]]) {
                ZCContact *contact = [self contactFromUserDictionary:raw];
                if (contact) [users addObject:contact];
            }
        }
        NSMutableArray *groups = [NSMutableArray array];
        for (id raw in rawGroups) {
            if ([raw isKindOfClass:[NSDictionary class]]) {
                ZCContact *contact = [self contactFromGroupDictionary:raw];
                if (contact) [groups addObject:contact];
            }
        }
        if (completion) completion([users copy], [groups copy], nil);
    }];
}

- (void)fetchDiscoverGroupsWithCompletion:(ZCGroupsCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"get_discover_groups" params:@{@"offset": @0, @"limit": @50} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSArray *rawGroups = [data[@"groups"] isKindOfClass:[NSArray class]] ? data[@"groups"] : @[];
        NSMutableArray *groups = [NSMutableArray array];
        for (id raw in rawGroups) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            ZCContact *group = [self contactFromGroupDictionary:raw];
            if (group) [groups addObject:group];
        }
        if (completion) completion([groups copy], nil);
    }];
}

#pragma mark - Jubo

- (void)fetchJuboListBeforeID:(NSString *)beforeID completion:(ZCJuboCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, NO, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    if (beforeID.length > 0) {
        params[@"before_id"] = beforeID;
    }
    [self postAction:@"jubo_list" params:params completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, NO, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSArray *rawItems = [data[@"items"] isKindOfClass:[NSArray class]] ? data[@"items"] : @[];
        NSMutableArray *posts = [NSMutableArray arrayWithCapacity:rawItems.count];
        for (id raw in rawItems) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            ZCJuboPost *post = [ZCJuboPost postWithDictionary:raw];
            if (post.postID.length > 0 || post.content.length > 0) {
                [posts addObject:post];
            }
        }
        id hasMoreValue = data[@"hasMore"];
        BOOL hasMore = NO;
        if ([hasMoreValue isKindOfClass:[NSNumber class]]) {
            hasMore = [hasMoreValue boolValue];
        } else if ([hasMoreValue isKindOfClass:[NSString class]]) {
            hasMore = [hasMoreValue boolValue] || [[hasMoreValue lowercaseString] isEqualToString:@"true"];
        }
        if (completion) completion([posts copy], hasMore, nil);
    }];
}

- (void)postJuboContent:(NSString *)content completion:(ZCErrorCompletion)completion {
    [self postJuboContent:content images:nil completion:completion];
}

- (void)postJuboContent:(NSString *)content images:(NSArray *)images completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *text = [content stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray *validImages = [NSMutableArray array];
    for (id item in images) {
        NSString *url = ZCStringValue(item);
        if (url.length > 0) [validImages addObject:url];
    }
    if (text.length == 0 && validImages.count == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"写点什么，或者加张图片"));
        return;
    }
    NSString *badJuboWord = ZCFindForbiddenWord(text);
    if (badJuboWord.length > 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, [NSString stringWithFormat:@"内容包含「%@」，禁止发布", badJuboWord]));
        return;
    }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    params[@"content"] = text;
    if (validImages.count > 0) {
        NSData *jsonData = ZCJSONSerializeObject([validImages copy]);
        NSString *json = jsonData ? [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding] : nil;
        if (json.length > 0) params[@"images"] = json;
    }
    [self postAction:@"jubo_post" params:params completion:^(NSDictionary *response, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)fetchJuboDetailWithID:(NSString *)postID completion:(ZCJuboDetailCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *identifier = ZCStringValue(postID);
    if (identifier.length == 0) {
        if (completion) completion(nil, nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"动态不存在"));
        return;
    }
    [self postAction:@"jubo_detail" params:@{@"id": @([identifier integerValue])} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSDictionary *item = [data[@"item"] isKindOfClass:[NSDictionary class]] ? data[@"item"] : nil;
        if (!item) {
            if (completion) completion(nil, nil, ZCMakeError(ZCChatServiceErrorServer, @"这条巨博不存在或已删除"));
            return;
        }
        NSArray *rawComments = [data[@"comments"] isKindOfClass:[NSArray class]] ? data[@"comments"] : @[];
        NSMutableArray *comments = [NSMutableArray arrayWithCapacity:rawComments.count];
        for (id raw in rawComments) {
            if ([raw isKindOfClass:[NSDictionary class]]) [comments addObject:raw];
        }
        if (completion) completion([ZCJuboPost postWithDictionary:item], [comments copy], nil);
    }];
}

- (void)likeJuboWithID:(NSString *)postID completion:(ZCJuboLikeCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(NO, 0, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *identifier = ZCStringValue(postID);
    if (identifier.length == 0) {
        if (completion) completion(NO, 0, ZCMakeError(ZCChatServiceErrorInvalidInput, @"动态不存在"));
        return;
    }
    [self postAction:@"jubo_like" params:@{@"id": @([identifier integerValue])} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(NO, 0, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        if (completion) completion([data[@"liked"] boolValue], MAX(0, [data[@"likes"] integerValue]), nil);
    }];
}

- (void)commentJuboWithID:(NSString *)postID content:(NSString *)content image:(NSString *)image completion:(ZCJuboCommentCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *identifier = ZCStringValue(postID);
    NSString *text = [ZCStringValue(content) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *imageURL = ZCStringValue(image);
    if (identifier.length == 0 || (text.length == 0 && imageURL.length == 0)) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"写点什么再评论"));
        return;
    }
    NSString *badCommentWord = ZCFindForbiddenWord(content);
    if (badCommentWord.length > 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, [NSString stringWithFormat:@"内容包含「%@」，禁止评论", badCommentWord]));
        return;
    }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    params[@"id"] = @([identifier integerValue]);
    params[@"content"] = text;
    if (imageURL.length > 0) params[@"image"] = imageURL;
    [self postAction:@"jubo_comment" params:params completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSDictionary *comment = [data[@"comment"] isKindOfClass:[NSDictionary class]] ? data[@"comment"] : nil;
        if (!comment) {
            comment = @{@"name": self.currentUsername ?: @"我", @"avatar": self.currentUserAvatar ?: @"",
                        @"content": text, @"image": imageURL, @"created_at": @((NSInteger)[[NSDate date] timeIntervalSince1970])};
        }
        if (completion) completion(comment, nil);
    }];
}

- (void)uploadJuboImageData:(NSData *)jpegData completion:(ZCJuboUploadCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (jpegData.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"图片数据为空"));
        return;
    }
    NSString *dataURL = [@"data:image/jpeg;base64," stringByAppendingString:ZCBase64Encode(jpegData)];
    [self postAction:@"jubo_upload_image" params:@{@"image_data": dataURL} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSString *url = ZCStringValue(data[@"url"]);
        if (url.length == 0) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, @"图片上传失败，服务器未返回地址"));
            return;
        }
        if (completion) completion(url, nil);
    }];
}

- (void)deleteJuboWithID:(NSString *)postID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *identifier = ZCStringValue(postID);
    if (identifier.length == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"动态不存在"));
        return;
    }
    [self postAction:@"jubo_delete" params:@{@"id": identifier} completion:^(NSDictionary *response, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)addFriendWithID:(NSString *)userID message:(NSString *)message completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (userID.length == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"用户不存在"));
        return;
    }
    id friendValue = ZCIsDigits(userID) ? @([userID longLongValue]) : userID;
    [self postAction:@"add_friend" params:@{@"friend_id": friendValue, @"message": message ?: @""} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        NSDictionary *friendDict = [data[@"friend"] isKindOfClass:[NSDictionary class]] ? data[@"friend"] : nil;
        if (friendDict) {
            ZCContact *friend = [self contactFromUserDictionary:friendDict];
            if (friend) {
                friend.isFriend = YES;
                self.contactsByID[friend.userID] = friend;
                [self sortContactsAndNotify:YES];
            }
        }
        if (completion) completion(nil);
    }];
}

- (void)deleteFriendWithID:(NSString *)userID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    id friendValue = ZCIsDigits(userID) ? @([userID longLongValue]) : userID;
    [self postAction:@"delete_friend" params:@{@"friend_id": friendValue} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        [self.contactsByID removeObjectForKey:userID];
        if ([self.activePeerID isEqualToString:userID]) {
            self.activePeerID = nil;
        }
        [self sortContactsAndNotify:YES];
        if (completion) completion(nil);
    }];
}

- (void)setRemark:(NSString *)remark forFriendID:(NSString *)userID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    id friendValue = ZCIsDigits(userID) ? @([userID longLongValue]) : userID;
    NSString *trimmed = [remark stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [self postAction:@"set_friend_remark" params:@{@"friend_id": friendValue, @"remark": trimmed ?: @""} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        ZCContact *contact = self.contactsByID[userID];
        if (contact) {
            contact.remark = trimmed;
            contact.displayName = trimmed.length > 0 ? trimmed : contact.username;
            [self sortContactsAndNotify:YES];
        }
        if (completion) completion(nil);
    }];
}

- (void)fetchRequestsWithCompletion:(ZCRequestsCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"get_notifications" params:@{} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSArray *friends = [data[@"friend_requests"] isKindOfClass:[NSArray class]] ? data[@"friend_requests"] : @[];
        NSArray *joins = [data[@"join_requests"] isKindOfClass:[NSArray class]] ? data[@"join_requests"] : @[];
        if (completion) completion(friends, joins, nil);
    }];
}

- (void)acceptFriendRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion {
    [self requestAction:@"accept_friend" requestID:requestID completion:completion];
}

- (void)rejectFriendRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion {
    [self requestAction:@"reject_friend" requestID:requestID completion:completion];
}

- (void)acceptJoinRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion {
    [self requestAction:@"accept_join" requestID:requestID completion:completion];
}

- (void)rejectJoinRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion {
    [self requestAction:@"reject_join" requestID:requestID completion:completion];
}

- (void)requestAction:(NSString *)action requestID:(NSString *)requestID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    id value = ZCIsDigits(requestID) ? @([requestID longLongValue]) : requestID;
    [self postAction:action params:@{@"request_id": value} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        [self fetchContactsWithCompletion:^(NSArray *contacts, NSError *fetchError) {
            if (completion) completion(fetchError);
        }];
    }];
}

- (void)fetchGroupMembersWithGroupID:(NSString *)groupID completion:(ZCGroupMembersCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSNumber *gidValue = @([groupID longLongValue]);
    [self postAction:@"get_group_members" params:@{@"group_id": gidValue} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSArray *rawMembers = [data[@"members"] isKindOfClass:[NSArray class]] ? data[@"members"] : @[];
        NSMutableArray *members = [NSMutableArray array];
        for (id raw in rawMembers) {
            if (![raw isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            NSDictionary *dict = (NSDictionary *)raw;
            NSString *memberID = ZCStringValue(dict[@"user_id"]);
            if (memberID.length == 0) {
                continue;
            }
            NSDictionary *info = [dict[@"user_info"] isKindOfClass:[NSDictionary class]] ? dict[@"user_info"] : @{};
            ZCContact *member = [[ZCContact alloc] init];
            member.userID = memberID;
            member.chatType = @"private";
            member.username = ZCStringValue(info[@"username"]);
            member.displayName = member.username;
            member.avatarPath = ZCStringValue(info[@"avatar"]);
            member.role = ZCStringValue(dict[@"role"]);
            member.isFriend = [self.contactsByID[memberID] isFriend];
            if (member.avatarPath.length > 0) {
                self.avatarsByUserID[memberID] = member.avatarPath;
            }
            [members addObject:member];
        }
        if (completion) completion([members copy], nil);
    }];
}

- (void)createGroupWithName:(NSString *)name completion:(ZCGroupCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *trimmed = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"请输入群名称"));
        return;
    }
    [self postAction:@"request_create_group" params:@{@"group_name": trimmed} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSDictionary *groupDict = [data[@"group"] isKindOfClass:[NSDictionary class]] ? data[@"group"] : nil;
        ZCContact *group = nil;
        if (groupDict) {
            group = [self contactFromGroupDictionary:groupDict];
        }
        if (!group) {
            NSString *gid = ZCStringValue(data[@"group_id"]);
            if (gid.length == 0) gid = ZCStringValue(data[@"id"]);
            if (gid.length > 0) {
                group = [[ZCContact alloc] init];
                group.userID = ZCGroupChatKey(gid);
                group.chatType = @"group";
                group.username = ZCStringValue(data[@"group_name"]);
                if (group.username.length == 0) group.username = trimmed;
                group.displayName = group.username;
                group.role = @"owner";
                group.memberCount = 1;
                group.isMember = YES;
            }
        }
        if (group) {
            group.isMember = YES;
            group.role = group.role.length > 0 ? group.role : @"owner";
            self.contactsByID[group.userID] = group;
            [self sortContactsAndNotify:YES];
        }
        if (completion) completion(group, nil);
    }];
}

- (void)joinGroupWithID:(NSString *)groupID message:(NSString *)message completion:(ZCGroupCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSNumber *gidValue = @([groupID longLongValue]);
    [self postAction:@"join_group" params:@{@"group_id": gidValue, @"message": message ?: @""} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        BOOL joined = [ZCStringValue(data[@"joined"]) boolValue];
        ZCContact *group = nil;
        if (joined) {
            NSDictionary *groupDict = [data[@"group"] isKindOfClass:[NSDictionary class]] ? data[@"group"] : nil;
            if (groupDict) {
                group = [self contactFromGroupDictionary:groupDict];
            }
            if (!group) {
                group = self.contactsByID[ZCGroupChatKey(groupID)];
            }
            if (group) {
                group.isMember = YES;
                if (group.role.length == 0) group.role = @"member";
                self.contactsByID[group.userID] = group;
                [self sortContactsAndNotify:YES];
            } else {
                [self fetchContactsWithCompletion:nil];
            }
        }
        if (completion) completion(group, nil);
    }];
}

- (void)renameGroupWithID:(NSString *)groupID name:(NSString *)name completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *trimmed = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"请输入群名称"));
        return;
    }
    NSNumber *gidValue = @([groupID longLongValue]);
    [self postAction:@"rename_group" params:@{@"group_id": gidValue, @"group_name": trimmed} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        ZCContact *contact = self.contactsByID[ZCGroupChatKey(groupID)];
        if (contact) {
            contact.username = trimmed;
            contact.displayName = trimmed;
            [self sortContactsAndNotify:YES];
        }
        if (completion) completion(nil);
    }];
}

- (void)setGroupAnnouncement:(NSString *)announcement groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSNumber *gidValue = @([groupID longLongValue]);
    NSString *trimmed = [announcement stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [self postAction:@"set_announcement" params:@{@"group_id": gidValue, @"announcement": trimmed ?: @""} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        ZCContact *contact = self.contactsByID[ZCGroupChatKey(groupID)];
        if (contact) {
            contact.announcement = trimmed;
            [self sortContactsAndNotify:YES];
        }
        if (completion) completion(nil);
    }];
}

- (void)removeGroupMember:(NSString *)userID groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    id target = ZCIsDigits(userID) ? @([userID longLongValue]) : userID;
    [self postAction:@"remove_member" params:@{@"group_id": @([groupID longLongValue]), @"target_id": target} completion:^(NSDictionary *response, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)setGroupAdmin:(BOOL)admin forUserID:(NSString *)userID groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    id target = ZCIsDigits(userID) ? @([userID longLongValue]) : userID;
    [self postAction:@"set_admin" params:@{@"group_id": @([groupID longLongValue]), @"target_id": target, @"type": (admin ? @"add" : @"remove")} completion:^(NSDictionary *response, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)leaveGroupWithID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"leave_group" params:@{@"group_id": @([groupID longLongValue])} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSString *key = ZCGroupChatKey(groupID);
        [self.contactsByID removeObjectForKey:key];
        if ([self.activePeerID isEqualToString:key]) self.activePeerID = nil;
        [self sortContactsAndNotify:YES];
        if (completion) completion(nil);
    }];
}

- (void)disbandGroupWithID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"disband_group" params:@{@"group_id": @([groupID longLongValue])} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSString *key = ZCGroupChatKey(groupID);
        [self.contactsByID removeObjectForKey:key];
        if ([self.activePeerID isEqualToString:key]) self.activePeerID = nil;
        [self sortContactsAndNotify:YES];
        if (completion) completion(nil);
    }];
}

- (void)updateUsername:(NSString *)username completion:(ZCUsernameCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    NSString *trimmed = [username stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!ZCIsValidOnlineUsername(trimmed)) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"用户名需为 3-15 位中文、英文、数字或下划线"));
        }
        return;
    }
    NSString *badNameWord = ZCFindForbiddenWord(trimmed);
    if (badNameWord.length > 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, [NSString stringWithFormat:@"内容包含「%@」，禁止使用该用户名", badNameWord]));
        return;
    }
    [self postAction:@"update_username" params:@{@"username": trimmed} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) {
                completion(nil, error);
            }
            return;
        }
        self.currentUsername = trimmed;
        [[ZCSession sharedSession] updateOnlineUsername:trimmed];
        [self notifyContactsChanged];
        [self notifyMessagesChangedForPeer:nil];
        if (completion) {
            completion(trimmed, nil);
        }
    }];
}

- (void)setInvisible:(BOOL)invisible hours:(NSInteger)hours completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSInteger safeHours = invisible ? MAX(1, hours) : 0;
    [self postAction:@"set_invisible" params:@{@"enabled": @(invisible ? 1 : 0), @"invisible": @(invisible), @"hours": @(safeHours)} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        self.invisibleEnabled = invisible;
        self.invisibleUntil = invisible ? [NSDate dateWithTimeIntervalSinceNow:safeHours * 3600.0] : nil;
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        id untilRaw = data[@"invisibleUntil"] ?: data[@"invisible_until"];
        if ([untilRaw isKindOfClass:[NSNumber class]]) {
            NSTimeInterval timestamp = [untilRaw doubleValue];
            if (timestamp > 100000000000.0) timestamp /= 1000.0;
            if (timestamp > 0) self.invisibleUntil = [NSDate dateWithTimeIntervalSince1970:timestamp];
        } else if (ZCStringValue(untilRaw).length > 0) {
            NSDate *serverDate = ZCParseServerDate(ZCStringValue(untilRaw));
            if (serverDate) self.invisibleUntil = serverDate;
        }
        [self notifyContactsChanged];
        if (completion) completion(nil);
    }];
}

- (void)setAccountSearchable:(BOOL)searchable completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"set_searchable" params:@{@"enabled": @(searchable ? 1 : 0), @"searchable": @(searchable)} completion:^(NSDictionary *response, NSError *error) {
        if (!error) {
            self.accountSearchable = searchable;
            [self notifyContactsChanged];
        }
        if (completion) completion(error);
    }];
}

- (void)startAckTimerForFrameDictionary:(NSDictionary *)frame {
    NSInteger seq = [frame[@"client_seq"] integerValue];
    if (seq <= 0) {
        return;
    }
    NSTimer *old = self.ackTimers[@(seq)];
    [old invalidate];
    NSString *msgType = [frame[@"msg_type"] isKindOfClass:[NSString class]] ? frame[@"msg_type"] : nil;
    NSTimeInterval timeout = ([msgType isEqualToString:@"image"] || [msgType isEqualToString:@"voice"]) ? 30.0 : 15.0;
    NSTimer *timer = [NSTimer timerWithTimeInterval:timeout
                                             target:self
                                           selector:@selector(ackTimerFired:)
                                           userInfo:@(seq)
                                            repeats:NO];
    self.ackTimers[@(seq)] = timer;
    ZCAddTimerToMainRunLoop(timer);
}

- (void)failPendingMessageForSeq:(NSInteger)seq {
    NSTimer *timer = self.ackTimers[@(seq)];
    [timer invalidate];
    [self.ackTimers removeObjectForKey:@(seq)];
    NSString *peerID = self.seqPeerMap[@(seq)];
    if (peerID.length == 0) {
        return;
    }
    ZCMessage *message = [self.store messageForPeer:peerID clientSeq:seq];
    if (message && message.pending) {
        message.pending = NO;
        message.failed = YES;
        [self.store upsertMessage:message forPeer:peerID];
        [self notifyMessagesChangedForPeer:peerID];
    }
}

- (void)ackTimerFired:(NSTimer *)timer {
    NSInteger seq = [timer.userInfo integerValue];
    [self.ackTimers removeObjectForKey:@(seq)];
    NSString *peerID = self.seqPeerMap[@(seq)];
    if (peerID.length == 0) {
        return;
    }
    ZCMessage *message = [self.store messageForPeer:peerID clientSeq:seq];
    if (message && message.pending) {
        message.pending = NO;
        message.failed = YES;
        [self.store upsertMessage:message forPeer:peerID];
        [self notifyMessagesChangedForPeer:peerID];
    }
}

- (void)markReadWithPeer:(NSString *)peerID {
    if (peerID.length == 0) {
        return;
    }
    BOOL changed = NO;
    if ([self.unreadByPeer[peerID] integerValue] != 0) {
        self.unreadByPeer[peerID] = @0;
        changed = YES;
    }
    ZCContact *contact = self.contactsByID[peerID];
    if (contact && contact.unreadCount != 0) {
        contact.unreadCount = 0;
        changed = YES;
    }
    if (changed) {
        [self notifyContactsChanged];
    }
    [self sendMarkReadActionForPeer:peerID];
}

- (void)sendMarkReadActionForPeer:(NSString *)peerID {
    if (!self.loggedIn || peerID.length == 0) {
        return;
    }
    NSString *chatType = ZCIsGroupChatKey(peerID) ? @"group" : @"private";
    NSString *rawID = ZCChatIDFromKey(peerID);
    id chatIDValue = ZCIsDigits(rawID) ? @([rawID longLongValue]) : rawID;
    [self postAction:@"mark_read" params:@{@"chat_type": chatType, @"chat_id": chatIDValue} completion:nil];
}

- (NSInteger)unreadCountForPeer:(NSString *)peerID {
    return [self.unreadByPeer[peerID] integerValue];
}

- (void)setActivePeerID:(NSString *)peerID {
    _activePeerID = [peerID copy];
}

#pragma mark - Polling & app lifecycle

- (void)startPolling {
    [self.pollTimer invalidate];
    self.pollTimer = [NSTimer timerWithTimeInterval:60.0 target:self selector:@selector(pollTimerFired) userInfo:nil repeats:YES];
    ZCAddTimerToMainRunLoop(self.pollTimer);
}

- (void)stopTimers {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    [self.pingTimer invalidate];
    self.pingTimer = nil;
    [self.reconnectTimer invalidate];
    self.reconnectTimer = nil;
    [self.refreshTokenWatchdog invalidate];
    self.refreshTokenWatchdog = nil;
    [self.sessionRetryTimer invalidate];
    self.sessionRetryTimer = nil;
    // 会话停止/切换时让在途的 token 刷新回调失效，避免把旧会话的 wsToken 应用到新会话。
    self.refreshGeneration += 1;
    self.refreshingToken = NO;
}

// 后台轮询/探测请求偶发认证提示时，二次确认会话是否真的失效，避免弱网下误踢下线。
- (void)confirmSessionStillValidWithCompletion:(void (^)(BOOL valid))completion {
    [self postAction:@"get_initial_data" params:@{} notifyAuthFailure:NO completion:^(NSDictionary *response, NSError *error) {
        if (completion) completion(!error || error.code != ZCChatServiceErrorAuth);
    }];
}

- (void)pollTimerFired {
    if (!self.loggedIn) {
        return;
    }
    [self refreshOnlineStatusWithCompletion:nil];
}

- (void)appDidBecomeActive:(NSNotification *)notification {
    if (self.sessionRestorePending && !self.resumeAttemptInFlight) {
        [self.sessionRetryTimer invalidate];
        self.sessionRetryTimer = nil;
        [self startResumeAttemptForGeneration:self.resumeGeneration];
        return;
    }
    if (!self.loggedIn) {
        return;
    }
    // 从后台回来时 CSRF 可能已过期：先静默刷新页面 token，再刷新在线状态/重连。
    BOOL csrfStale = self.csrfToken.length == 0 ||
        (!self.csrfTokenUpdatedAt || [[NSDate date] timeIntervalSinceDate:self.csrfTokenUpdatedAt] > 60.0);
    if (csrfStale) {
        [self refreshCSRFTokenWithCompletion:nil];
    }
    [self refreshOnlineStatusWithCompletion:nil];
    if (self.socket == nil) {
        // 回到前台时立即重连：清掉退避等待与过长的重连间隔，避免「重连半天连不上」。
        [self.reconnectTimer invalidate];
        self.reconnectTimer = nil;
        self.reconnectDelay = 1;
        [self connectWebSocket];
    } else if (self.socket.isOpen) {
        if (self.lastPongAt && [[NSDate date] timeIntervalSinceDate:self.lastPongAt] > 60.0) {
            [self.socket close];
        }
    } else if (self.reconnectTimer == nil && !self.refreshingToken) {
        // socket 对象仍在但尚未 connected（例如后台被挂起的连接），补一次重连调度。
        [self scheduleReconnect];
    }
}

#pragma mark - WebSocket

- (void)connectWebSocket {
    if (!self.loggedIn || self.wsURLString.length == 0 || self.wsToken.length == 0) {
        return;
    }
    if (self.socket != nil) {
        return;
    }
    if (self.intentionalDisconnect) {
        return;
    }
    NSString *separator = [self.wsURLString rangeOfString:@"?"].location != NSNotFound ? @"&" : @"?";
    NSString *fullURLString = [NSString stringWithFormat:@"%@%@token=%@", self.wsURLString, separator, ZCPercentEncode(self.wsToken)];
    NSURL *url = [NSURL URLWithString:fullURLString];
    if (!url) {
        [self scheduleReconnect];
        return;
    }
    ZCEventTrace(@"remote_ws_create");
    ZCWebSocket *socket = [[ZCWebSocket alloc] initWithURL:url];
    socket.delegate = self;
    self.socket = socket;
    [socket connect];
}

- (void)closeSocketQuietly {
    ZCEventTrace(@"remote_ws_close_quietly");
    if (self.socket) {
        self.intentionalDisconnect = YES;
        self.socket.delegate = nil;
        [self.socket close];
        self.socket = nil;
        self.intentionalDisconnect = NO;
    }
    [self.pingTimer invalidate];
    self.pingTimer = nil;
    [self.reconnectTimer invalidate];
    self.reconnectTimer = nil;
}

- (void)scheduleReconnect {
    if (!self.loggedIn) {
        return;
    }
    [self.reconnectTimer invalidate];
    NSInteger delay = self.reconnectDelay > 0 ? self.reconnectDelay : 1;
    self.reconnectDelay = MIN(self.reconnectDelay * 2, 30);
    self.reconnectTimer = [NSTimer timerWithTimeInterval:(NSTimeInterval)delay
                                                  target:self
                                                selector:@selector(reconnectTimerFired)
                                                userInfo:nil
                                                 repeats:NO];
    ZCAddTimerToMainRunLoop(self.reconnectTimer);
    ZCEventTrace([NSString stringWithFormat:@"remote_ws_reconnect_scheduled delay=%ld", (long)delay]);
}

- (void)reconnectTimerFired {
    self.reconnectTimer = nil;
    ZCEventTrace(@"remote_ws_reconnect_fire");
    if (!self.loggedIn) {
        return;
    }
    [self connectWebSocket];
}

- (void)handleSocketDown {
    if (self.intentionalDisconnect) {
        return;
    }
    ZCEventTrace(@"remote_ws_down");
    // 断开后立刻摘除 delegate，防止迟到的 CFStream 回调重复触发重连。
    self.socket.delegate = nil;
    self.socket = nil;
    [self.pingTimer invalidate];
    self.pingTimer = nil;
    [self notifyConnectionChanged];
    if (!self.loggedIn) {
        return;
    }
    self.failCount += 1;
    [self scheduleReconnect];
    if (self.failCount >= 2) {
        [self refreshWSToken];
    }
}

- (void)invalidateRefreshTokenWatchdog {
    [self.refreshTokenWatchdog invalidate];
    self.refreshTokenWatchdog = nil;
}

- (void)refreshTokenWatchdogFired {
    self.refreshTokenWatchdog = nil;
    if (!self.refreshingToken) {
        return;
    }
    // 与官方 Web 端 _refreshingToken 的 16s 解锁一致：请求卡死时自动解锁，
    // 否则 refreshingToken 会永久为 YES，再也不会刷新 ws_token，导致「重连还连不上」。
    ZCEventTrace(@"remote_refresh_token_watchdog");
    self.refreshGeneration += 1;
    self.refreshingToken = NO;
    [self scheduleReconnect];
}

- (void)refreshWSToken {
    if (self.refreshingToken || !self.loggedIn) {
        return;
    }
    self.refreshingToken = YES;
    self.refreshGeneration += 1;
    NSInteger generation = self.refreshGeneration;
    ZCEventTrace(@"remote_refresh_token_begin");
    [self invalidateRefreshTokenWatchdog];
    self.refreshTokenWatchdog = [NSTimer timerWithTimeInterval:16.0
                                                        target:self
                                                      selector:@selector(refreshTokenWatchdogFired)
                                                      userInfo:nil
                                                       repeats:NO];
    ZCAddTimerToMainRunLoop(self.refreshTokenWatchdog);
    // 探测性请求不直接触发会话过期，避免弱网下一次认证提示就把用户踢回登录页。
    [self postAction:@"refresh_ws_token" params:@{} notifyAuthFailure:NO completion:^(NSDictionary *response, NSError *error) {
        if (generation != self.refreshGeneration) {
            return;
        }
        [self invalidateRefreshTokenWatchdog];
        self.refreshingToken = NO;
        ZCEventTrace(error ? @"remote_refresh_token_error" : @"remote_refresh_token_done");
        if (error) {
            if (error.code == ZCChatServiceErrorAuth && self.loggedIn) {
                [self confirmSessionStillValidWithCompletion:^(BOOL valid) {
                    if (!valid && self.loggedIn && !self.sessionRestorePending) {
                        [self startSessionReauthenticationWithMessage:error.localizedDescription];
                    }
                }];
            }
            return;
        }
        NSDictionary *data = response[@"data"];
        NSString *token = [data isKindOfClass:[NSDictionary class]] ? ZCStringValue(data[@"ws_token"]) : @"";
        if (token.length > 0) {
            self.wsToken = token;
            self.failCount = 0;
            self.reconnectDelay = 1;
            [self.reconnectTimer invalidate];
            self.reconnectTimer = nil;
            [self closeSocketQuietly];
            [self connectWebSocket];
            if (self.socket == nil && self.loggedIn) {
                [self scheduleReconnect];
            }
        }
    }];
}

- (void)startPingTimer {
    [self.pingTimer invalidate];
    self.pingTimer = [NSTimer timerWithTimeInterval:20.0 target:self selector:@selector(pingTimerFired) userInfo:nil repeats:YES];
    ZCAddTimerToMainRunLoop(self.pingTimer);
}

- (void)pingTimerFired {
    if (!self.socket.isOpen) {
        return;
    }
    if (self.lastPongAt && [[NSDate date] timeIntervalSinceDate:self.lastPongAt] > 60.0) {
        [self.socket close];
        return;
    }
    NSString *ping = ZCJSONStringFromDictionary(@{@"type": @"ping"});
    if (ping.length > 0) {
        [self.socket sendText:ping];
    }
}

- (void)flushPendingFrames {
    if (!self.socket.isOpen) {
        return;
    }
    NSArray *frames = [self.pendingFrames copy];
    for (NSString *json in frames) {
        if (![self.socket sendText:json]) {
            break;
        }
        [self.pendingFrames removeObject:json];
        NSDictionary *dict = ZCJSONDictionaryFromData([json dataUsingEncoding:NSUTF8StringEncoding]);
        [self startAckTimerForFrameDictionary:dict];
    }
}

- (void)webSocketDidOpen:(ZCWebSocket *)webSocket {
    ZCEventTrace(@"remote_ws_open");
    self.syncing = YES;
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ZCRemoteService *strongSelf = [weakSelf object];
        if (strongSelf) strongSelf.syncing = NO;
    });
    self.failCount = 0;
    self.reconnectDelay = 1;
    self.lastPongAt = [NSDate date];
    [self startPingTimer];
    [self notifyConnectionChanged];
    [self flushPendingFrames];
    NSString *sync = ZCJSONStringFromDictionary(@{
        @"type": @"sync",
        @"last_private_id": @(self.lastPrivateMsgID),
        @"last_group_id": @(self.lastGroupMsgID)
    });
    if (sync.length > 0) {
        [webSocket sendText:sync];
    }
}

- (void)webSocket:(ZCWebSocket *)webSocket didReceiveText:(NSString *)text {
    self.lastPongAt = [NSDate date];
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *message = ZCJSONDictionaryFromData(data);
    if (!message) {
        return;
    }
    NSString *type = ZCStringValue(message[@"type"]);
    if (![type isEqualToString:@"pong"]) {
        ZCEventTrace([NSString stringWithFormat:@"remote_ws_rx %@", type]);
    }
    if ([type isEqualToString:@"message"]) {
        NSString *chatType = ZCStringValue(message[@"chat_type"]);
        NSDictionary *payload = [message[@"message"] isKindOfClass:[NSDictionary class]] ? message[@"message"] : nil;
        if ([chatType isEqualToString:@"group"] && payload) {
            [self handleIncomingGroupMessage:payload];
        } else if ([chatType isEqualToString:@"private"] && payload) {
            [self handleIncomingMessage:payload];
        }
    } else if ([type isEqualToString:@"ack"]) {
        [self handleAck:message];
    } else if ([type isEqualToString:@"recall"]) {
        NSString *chatType = ZCStringValue(message[@"chat_type"]);
        if ([chatType isEqualToString:@"private"] || [chatType isEqualToString:@"group"]) {
            [self handleRecall:message];
        }
    } else if ([type isEqualToString:@"friend_added"] || [type isEqualToString:@"friend_removed"] ||
               [type isEqualToString:@"group_added"] || [type isEqualToString:@"group_removed"]) {
        [self fetchContactsWithCompletion:nil];
    } else if ([type isEqualToString:@"chat_delete_state"]) {
        long long cardID = [message[@"card_id"] longLongValue];
        NSString *state = ZCStringValue(message[@"state"]);
        NSString *peerID = ZCStringValue(message[@"peer_id"]);
        [self applyChatDeleteStateWithCardID:cardID state:state peerID:peerID];
    } else if ([type isEqualToString:@"sync_done"]) {
        self.syncing = NO;
    } else if ([type isEqualToString:@"group_banned"]) {
        NSString *gid = ZCStringValue(message[@"group_id"]);
        ZCContact *contact = self.contactsByID[ZCGroupChatKey(gid)];
        if (contact) {
            contact.banned = [message[@"banned"] boolValue];
            [self notifyContactsChanged];
        }
    } else if ([type isEqualToString:@"session_kicked"] || [type isEqualToString:@"banned"]) {
        NSString *notice = ZCStringValue(message[@"msg"]);
        NSString *fallback = [type isEqualToString:@"banned"] ? @"账号已被封禁，即将退出登录" : @"该设备已下线，请重新登录";
        [self notifySessionExpiredWithMessage:(notice.length > 0 ? notice : fallback)];
    } else if ([type isEqualToString:@"error"]) {
        if ([message[@"muted"] boolValue]) {
            [self applyAccountMutedFlag:YES
                              muteUntil:ZCStringValue(message[@"mute_until"] ?: message[@"muteUntil"])
                             muteReason:ZCStringValue(message[@"mute_reason"] ?: message[@"muteReason"])];
        }
        NSString *notice = ZCStringValue(message[@"msg"]);
        if (notice.length > 0) {
            [[NSNotificationCenter defaultCenter] postNotificationName:ZCServiceNoticeNotification
                                                                object:self
                                                              userInfo:@{ZCErrorMessageKey: notice}];
        }
    }
}

- (void)webSocket:(ZCWebSocket *)webSocket didFailWithError:(NSError *)error {
    ZCWebSocket *keepAlive = webSocket;
    (void)keepAlive;
    ZCEventTrace([NSString stringWithFormat:@"remote_ws_fail code=%ld", (long)error.code]);
    [self handleSocketDown];
}

- (void)webSocket:(ZCWebSocket *)webSocket didCloseWithCode:(NSInteger)code reason:(NSString *)reason {
    ZCWebSocket *keepAlive = webSocket;
    (void)keepAlive;
    ZCEventTrace([NSString stringWithFormat:@"remote_ws_close code=%ld", (long)code]);
    [self handleSocketDown];
}

// 应用在后台/锁屏时，收到他人消息发本地通知（VoIP keep-alive 保活时可达）
- (void)postLocalNotificationForMessage:(ZCMessage *)message contact:(ZCContact *)contact peerID:(NSString *)peerID {
    if (!ZCMessageNotificationsEnabled()) {
        return;
    }
    if ([[UIApplication sharedApplication] applicationState] == UIApplicationStateActive) {
        return;
    }
    NSString *preview = ZCPreviewTextForMessage(message.text, message.msgType, message.recalled);
    if (preview.length == 0) {
        preview = @"[消息]";
    }
    BOOL isGroup = ZCIsGroupChatKey(peerID);
    NSString *sender = message.senderName.length > 0 ? message.senderName : @"";
    NSString *body = nil;
    if (isGroup) {
        NSString *groupName = contact.displayName.length > 0 ? contact.displayName : @"群聊";
        body = sender.length > 0
            ? [NSString stringWithFormat:@"[%@] %@: %@", groupName, sender, preview]
            : [NSString stringWithFormat:@"[%@] %@", groupName, preview];
    } else {
        NSString *name = contact.displayName.length > 0 ? contact.displayName : sender;
        body = sender.length > 0
            ? [NSString stringWithFormat:@"%@: %@", (name.length > 0 ? name : sender), preview]
            : preview;
    }
    UILocalNotification *notification = [[UILocalNotification alloc] init];
    notification.alertBody = body;
    notification.alertAction = @"查看";
    notification.soundName = contact.muted ? nil : UILocalNotificationDefaultSoundName;
    notification.userInfo = @{@"peerID": peerID ?: @""};
    [[UIApplication sharedApplication] presentLocalNotificationNow:notification];
}

- (void)handleIncomingMessage:(NSDictionary *)dict {
    ZCEventTrace(@"remote_incoming_begin");
    ZCMessage *message = [self messageFromOfficialDictionary:dict];
    if (message.fromID.length == 0 && message.toID.length == 0) {
        return;
    }
    BOOL outgoing = [message.fromID isEqualToString:self.currentUserID];
    NSString *peerID = outgoing ? message.toID : message.fromID;
    if (peerID.length == 0) {
        return;
    }
    if (ZCIsDigits(message.messageID)) {
        long long mid = [message.messageID longLongValue];
        if (mid > self.lastPrivateMsgID) {
            self.lastPrivateMsgID = mid;
        }
    }
    ZCContact *contact = self.contactsByID[peerID];
    if (!contact) {
        contact = [[ZCContact alloc] init];
        contact.userID = peerID;
        contact.username = outgoing ? peerID : (message.senderName.length > 0 ? message.senderName : peerID);
        contact.displayName = contact.username;
        contact.avatarPath = outgoing ? nil : message.senderAvatar;
        contact.online = NO;
        self.contactsByID[peerID] = contact;
    }
    if (!outgoing && message.senderAvatar.length > 0 && message.fromID.length > 0) {
        self.avatarsByUserID[message.fromID] = message.senderAvatar;
    }
    [self.store upsertMessage:message forPeer:peerID];
    [self updateContact:contact withMessage:message];
    if (!outgoing) {
        if ([peerID isEqualToString:self.activePeerID]) {
            self.unreadByPeer[peerID] = @0;
            contact.unreadCount = 0;
            [self sendMarkReadActionForPeer:peerID];
        } else {
            NSInteger count = [self.unreadByPeer[peerID] integerValue] + 1;
            self.unreadByPeer[peerID] = @(count);
            contact.unreadCount = count;
        }
    } else {
        contact.unreadCount = [self.unreadByPeer[peerID] integerValue];
    }
    if (!outgoing) {
        [self postLocalNotificationForMessage:message contact:contact peerID:peerID];
    }
    [self sortContactsAndNotify:YES];
    [self notifyMessagesChangedForPeer:peerID];
    if (!outgoing) {
        [self checkSpecialCareForMessage:message contact:contact];
    }
    ZCEventTrace(@"remote_incoming_end");
}

- (void)handleIncomingGroupMessage:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSString *groupID = ZCStringValue(dict[@"group_id"]);
    if (groupID.length == 0) {
        return;
    }
    NSString *peerID = ZCGroupChatKey(groupID);
    ZCMessage *message = [self messageFromOfficialDictionary:dict];
    message.toID = peerID;
    if (message.fromID.length == 0 && message.text.length == 0) {
        return;
    }
    if (ZCIsDigits(message.messageID)) {
        long long mid = [message.messageID longLongValue];
        if (mid > self.lastGroupMsgID) {
            self.lastGroupMsgID = mid;
        }
    }
    BOOL outgoing = [message.fromID isEqualToString:self.currentUserID];
    ZCContact *contact = self.contactsByID[peerID];
    if (!contact) {
        contact = [[ZCContact alloc] init];
        contact.userID = peerID;
        contact.chatType = @"group";
        contact.username = @"群聊";
        contact.displayName = @"群聊";
        contact.online = NO;
        self.contactsByID[peerID] = contact;
    }
    [self.store upsertMessage:message forPeer:peerID];
    [self updateContact:contact withMessage:message];
    if (!outgoing) {
        if ([peerID isEqualToString:self.activePeerID]) {
            self.unreadByPeer[peerID] = @0;
            contact.unreadCount = 0;
            [self sendMarkReadActionForPeer:peerID];
        } else {
            NSInteger count = [self.unreadByPeer[peerID] integerValue] + 1;
            self.unreadByPeer[peerID] = @(count);
            contact.unreadCount = count;
        }
    } else {
        contact.unreadCount = [self.unreadByPeer[peerID] integerValue];
    }
    if (!outgoing) {
        [self postLocalNotificationForMessage:message contact:contact peerID:peerID];
    }
    [self sortContactsAndNotify:YES];
    [self notifyMessagesChangedForPeer:peerID];
}

- (void)handleAck:(NSDictionary *)message {
    NSInteger seq = [message[@"client_seq"] integerValue];
    if (seq <= 0) {
        return;
    }
    NSTimer *timer = self.ackTimers[@(seq)];
    if (timer) {
        [timer invalidate];
        [self.ackTimers removeObjectForKey:@(seq)];
    }
    NSString *peerID = self.seqPeerMap[@(seq)];
    if (peerID.length == 0) {
        for (ZCContact *contact in [self.contactsByID allValues]) {
            if ([self.store messageForPeer:contact.userID clientSeq:seq]) {
                peerID = contact.userID;
                break;
            }
        }
    }
    if (peerID.length == 0) {
        return;
    }
    [self.seqPeerMap removeObjectForKey:@(seq)];
    NSString *serverID = ZCStringValue(message[@"msg_id"]);
    NSDictionary *serverMessageDict = [message[@"message"] isKindOfClass:[NSDictionary class]] ? message[@"message"] : nil;
    ZCMessage *existing = [self.store messageForPeer:peerID clientSeq:seq];
    ZCMessage *merged = nil;
    if (serverMessageDict) {
        merged = [self messageFromOfficialDictionary:serverMessageDict];
        merged.clientSeq = seq;
        merged.pending = NO;
        merged.failed = NO;
        if (merged.messageID.length == 0 && serverID.length > 0) {
            merged.messageID = serverID;
        }
        if (merged.fromID.length == 0) merged.fromID = self.currentUserID;
        if (merged.toID.length == 0) merged.toID = peerID;
        if (existing) {
            if (ZCStringValue(serverMessageDict[@"msg_type"]).length == 0 && existing.msgType.length > 0) {
                merged.msgType = existing.msgType;
            }
            if (merged.senderName.length == 0 && existing.senderName.length > 0) {
                merged.senderName = existing.senderName;
            }
            if (merged.text.length == 0 && existing.text.length > 0) {
                merged.text = existing.text;
            }
        }
    } else if (existing) {
        merged = existing;
        if (serverID.length > 0) {
            merged.messageID = serverID;
        }
        merged.pending = NO;
        merged.failed = NO;
    }
    if (!merged) {
        return;
    }
    if (ZCIsGroupChatKey(peerID)) {
        if (merged.toID.length == 0 || ![merged.toID isEqualToString:peerID]) {
            merged.toID = peerID;
        }
        if (ZCIsDigits(merged.messageID)) {
            long long mid = [merged.messageID longLongValue];
            if (mid > self.lastGroupMsgID) {
                self.lastGroupMsgID = mid;
            }
        }
    } else if (ZCIsDigits(merged.messageID)) {
        long long mid = [merged.messageID longLongValue];
        if (mid > self.lastPrivateMsgID) {
            self.lastPrivateMsgID = mid;
        }
    }
    ZCMessage *stored = [self.store upsertMessage:merged forPeer:peerID];
    ZCContact *contact = self.contactsByID[peerID];
    if (contact) {
        [self updateContact:contact withMessage:stored];
    }
    [self sortContactsAndNotify:YES];
    [self notifyMessagesChangedForPeer:peerID];
}

#pragma mark - Z积分与签到

- (void)checkinWithCompletion:(ZCCheckinCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(0, 0, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [self postAction:@"checkin" params:@{} completion:^(NSDictionary *response, NSError *error) {
        ZCRemoteService *strongSelf = [weakSelf object];
        if (error) {
            if (completion) completion(0, 0, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSInteger gain = [data[@"gain"] integerValue];
        NSInteger streak = [data[@"streak"] integerValue];
        if (strongSelf) {
            if (data[@"balance"] != nil) strongSelf.zPointsBalance = [data[@"balance"] integerValue];
            strongSelf.checkinToday = YES;
            strongSelf.checkinStreak = streak;
            if (gain > 0) strongSelf.checkinGain = gain;
        }
        if (completion) completion(gain, streak, nil);
    }];
}

- (void)fetchPointHistoryWithCompletion:(ZCPointHistoryCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"get_point_history" params:@{} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSArray *items = [data[@"items"] isKindOfClass:[NSArray class]] ? data[@"items"] : @[];
        if (completion) completion(items, nil);
    }];
}

- (void)redeemCode:(NSString *)code completion:(ZCRedeemCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(0, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *trimmed = [code stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (completion) completion(0, ZCMakeError(ZCChatServiceErrorInvalidInput, @"请输入兑换码"));
        return;
    }
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [self postAction:@"redeem_code" params:@{@"code": trimmed} completion:^(NSDictionary *response, NSError *error) {
        ZCRemoteService *strongSelf = [weakSelf object];
        if (error) {
            if (completion) completion(0, error);
            return;
        }
        if (![response[@"success"] boolValue]) {
            NSString *msg = ZCStringValue(response[@"msg"]);
            if (completion) completion(0, ZCMakeError(ZCChatServiceErrorProtocol, msg.length > 0 ? msg : @"兑换失败"));
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        if (strongSelf && data[@"balance"] != nil) {
            strongSelf.zPointsBalance = [data[@"balance"] integerValue];
        }
        if (completion) completion([data[@"credit"] integerValue], nil);
    }];
}

#pragma mark - 小程序

- (void)fetchMiniAppsWithCompletion:(ZCMiniAppsCompletion)completion {
    [self fetchMiniAppsWithFavsCompletion:^(NSArray *mine, NSArray *all, NSArray *favs, NSError *error) {
        if (completion) completion(mine, all, error);
    }];
}

- (void)fetchMiniAppsWithFavsCompletion:(ZCMiniAppsFavsCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, nil, nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"miniapps_list" params:@{} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, nil, nil, error);
            return;
        }
        if (![response[@"success"] boolValue]) {
            NSString *msg = ZCStringValue(response[@"msg"]);
            if (completion) completion(nil, nil, nil, ZCMakeError(ZCChatServiceErrorProtocol, msg.length > 0 ? msg : @"加载失败"));
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSArray *mine = [data[@"mine"] isKindOfClass:[NSArray class]] ? data[@"mine"] : @[];
        NSArray *all = [data[@"all"] isKindOfClass:[NSArray class]] ? data[@"all"] : @[];
        NSArray *favs = [data[@"favs"] isKindOfClass:[NSArray class]] ? data[@"favs"] : @[];
        if (completion) completion(mine, all, favs, nil);
    }];
}

- (void)setMiniAppFavoriteWithRID:(NSString *)rid fav:(BOOL)fav completion:(ZCMiniAppFavCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (rid.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"小程序数据不完整"));
        return;
    }
    [self postAction:@"miniapp_fav" params:@{@"rid": rid, @"fav": @(fav ? 1 : 0)} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSArray *favs = [data[@"favs"] isKindOfClass:[NSArray class]] ? data[@"favs"] : nil;
        if (completion) completion(favs, nil);
    }];
}

- (void)fetchMiniAppDetailWithRID:(NSString *)rid completion:(ZCMiniAppDetailCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (rid.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"小程序不存在"));
        return;
    }
    [self postAction:@"miniapp_detail" params:@{@"rid": rid} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        if (![response[@"success"] boolValue]) {
            NSString *msg = ZCStringValue(response[@"msg"]);
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorProtocol, msg.length > 0 ? msg : @"打开失败"));
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        if (completion) completion(data, nil);
    }];
}

- (void)touchMiniAppWithRID:(NSString *)rid {
    if (!self.loggedIn || rid.length == 0) return;
    [self postAction:@"miniapp_touch" params:@{@"rid": rid} completion:nil];
}

- (void)reportMiniAppWithRID:(NSString *)rid reason:(NSString *)reason completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *trimmed = [reason stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length > 200) {
        trimmed = [trimmed substringToIndex:200];
    }
    [self postAction:@"miniapp_report" params:@{@"rid": rid ?: @"", @"reason": trimmed ?: @""} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        if (![response[@"success"] boolValue]) {
            NSString *msg = ZCStringValue(response[@"msg"]);
            if (completion) completion(ZCMakeError(ZCChatServiceErrorProtocol, msg.length > 0 ? msg : @"举报失败"));
            return;
        }
        if (completion) completion(nil);
    }];
}

- (void)deleteMiniAppWithID:(NSString *)appID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"miniapp_delete" params:@{@"id": appID ?: @""} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        if (![response[@"success"] boolValue]) {
            NSString *msg = ZCStringValue(response[@"msg"]);
            if (completion) completion(ZCMakeError(ZCChatServiceErrorProtocol, msg.length > 0 ? msg : @"删除失败"));
            return;
        }
        if (completion) completion(nil);
    }];
}

- (void)submitMiniAppWithRID:(NSString *)rid name:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html logoData:(NSData *)logoData completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *trimmedName = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmedName.length == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"请填写小程序名称"));
        return;
    }
    NSString *badMiniName = ZCFindForbiddenWord(trimmedName);
    if (badMiniName.length > 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, [NSString stringWithFormat:@"内容包含「%@」，禁止使用该名称", badMiniName]));
        return;
    }
    NSString *badMiniIntro = ZCFindForbiddenWord(intro);
    if (badMiniIntro.length > 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, [NSString stringWithFormat:@"内容包含「%@」，禁止发布", badMiniIntro]));
        return;
    }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    params[@"action"] = rid.length > 0 ? @"miniapp_update" : @"miniapp_publish";
    if (self.csrfToken.length > 0) {
        params[@"csrf_token"] = self.csrfToken;
    }
    if (rid.length > 0) {
        params[@"rid"] = rid;
    }
    params[@"name"] = trimmedName;
    params[@"intro"] = [intro stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    params[@"kind"] = [kind isEqualToString:@"game"] ? @"game" : @"app";

    NSString *trimmedHTML = [html stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL create = rid.length == 0;
    if (create && trimmedHTML.length == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"请粘贴 HTML 代码"));
        return;
    }

    ZCHTTPCompletion done = ^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSDictionary *json = ZCJSONDictionaryFromData(data);
        if (!json || ![json[@"success"] boolValue]) {
            NSDictionary *failData = [json[@"data"] isKindOfClass:[NSDictionary class]] ? json[@"data"] : nil;
            if ([failData[@"muted"] boolValue]) {
                [self applyAccountMutedFlag:YES muteUntil:ZCStringValue(failData[@"muteUntil"]) muteReason:ZCStringValue(failData[@"muteReason"])];
            }
            NSString *msg = ZCStringValue(json[@"msg"]);
            if (ZCIsCSRFErrorMessage(msg) || ZCIsAuthErrorMessage(msg)) {
                if (self.loggedIn && !self.sessionRestorePending) {
                    [self startSessionReauthenticationWithMessage:msg];
                }
                if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, msg.length > 0 ? msg : @"登录已过期，请重新登录"));
                return;
            }
            if (completion) completion(ZCMakeError(ZCChatServiceErrorServer, msg.length > 0 ? msg : @"提交失败"));
            return;
        }
        NSDictionary *okData = [json[@"data"] isKindOfClass:[NSDictionary class]] ? json[@"data"] : nil;
        NSString *savedRid = ZCStringValue(okData[@"rid"]);
        if (rid.length > 0) savedRid = rid;
        if (logoData.length > 0 && savedRid.length > 0) {
            [self uploadMiniAppLogoData:logoData rid:savedRid completion:^(NSString *logoURL, NSError *logoError) {
                if (completion) completion(logoError);
            }];
            return;
        }
        if (completion) completion(nil);
    };

    if (trimmedHTML.length > 0) {
        // 单文件：以 index.html 上传；多文件请前往网页端（客户端不提供多文件上传）
        [[ZCHTTPClient sharedClient] POSTMultipart:kZChatBaseURL
                                        parameters:params
                                         fileField:@"file"
                                          fileName:@"index.html"
                                          mimeType:@"text/html"
                                          fileData:[html dataUsingEncoding:NSUTF8StringEncoding]
                                           headers:[self actionHeaders]
                                        completion:done];
    } else {
        // 仅修改名称/简介，不动代码
        [[ZCHTTPClient sharedClient] POSTForm:kZChatBaseURL
                                   parameters:params
                                      headers:[self actionHeaders]
                                   completion:done];
    }
}

- (void)publishMiniAppWithName:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html completion:(ZCErrorCompletion)completion {
    [self submitMiniAppWithRID:nil name:name intro:intro kind:kind html:html logoData:nil completion:completion];
}

- (void)publishMiniAppWithName:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html logoData:(NSData *)logoData completion:(ZCErrorCompletion)completion {
    [self submitMiniAppWithRID:nil name:name intro:intro kind:kind html:html logoData:logoData completion:completion];
}

- (void)updateMiniAppWithRID:(NSString *)rid name:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html completion:(ZCErrorCompletion)completion {
    [self submitMiniAppWithRID:rid name:name intro:intro kind:kind html:html logoData:nil completion:completion];
}

- (BOOL)deleteFailedMessageWithID:(NSString *)messageID peerID:(NSString *)peerID {
    if (![self.store deleteFailedMessageWithID:messageID forPeer:peerID]) {
        return NO;
    }
    ZCContact *contact = self.contactsByID[peerID];
    if (contact) {
        ZCMessage *last = [self.store lastMessageForPeer:peerID];
        contact.lastMessage = last ? [self previewForLastMessage:last peerID:peerID] : nil;
        contact.lastTime = last.createdAt;
    }
    [self sortContactsAndNotify:YES];
    [self notifyMessagesChangedForPeer:peerID];
    return YES;
}

- (void)recallMessageWithID:(NSString *)messageID peerID:(NSString *)peerID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *msgID = ZCStringValue(messageID);
    if (msgID.length == 0 || [msgID longLongValue] <= 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"消息尚未同步，请稍后再试"));
        return;
    }
    BOOL isGroup = ZCIsGroupChatKey(peerID);
    NSMutableDictionary *frame = [NSMutableDictionary dictionary];
    frame[@"type"] = isGroup ? @"recall_group" : @"recall_private";
    frame[@"msg_id"] = @([msgID longLongValue]);
    if (isGroup) {
        frame[@"group_id"] = @([ZCChatIDFromKey(peerID) longLongValue]);
    }
    [self sendWebSocketFrameOrQueue:frame];

    // 乐观更新：本地立即标记撤回，服务端 recall 推送到达后是幂等合并
    NSString *changedPeer = [self.store markMessageRecalledWithID:msgID];
    if (changedPeer.length > 0) {
        ZCContact *contact = self.contactsByID[changedPeer];
        if (contact) {
            ZCMessage *last = [self.store lastMessageForPeer:changedPeer];
            if (last && [last.messageID isEqualToString:msgID]) {
                contact.lastMessage = [self previewForLastMessage:last peerID:contact.userID];
                contact.lastTime = last.createdAt;
            }
        }
        [self sortContactsAndNotify:YES];
        [self notifyMessagesChangedForPeer:changedPeer];
    }
    if (completion) completion(nil);
}

- (void)handleRecall:(NSDictionary *)message {
    NSString *msgID = ZCStringValue(message[@"msg_id"]);
    if (msgID.length == 0) {
        return;
    }
    NSString *peerID = [self.store markMessageRecalledWithID:msgID];
    if (peerID.length == 0) {
        return;
    }
    ZCContact *contact = self.contactsByID[peerID];
    if (contact) {
        ZCMessage *last = [self.store lastMessageForPeer:peerID];
        if (last && [last.messageID isEqualToString:msgID]) {
            contact.lastMessage = [self previewForLastMessage:last peerID:contact.userID];
            contact.lastTime = last.createdAt;
        }
    }
    [self sortContactsAndNotify:YES];
    [self notifyMessagesChangedForPeer:peerID];
}


#pragma mark - 群邀请、禁言配套、特别关心、置顶免打扰

- (void)acceptGroupInviteWithGroupID:(NSString *)groupID completion:(ZCInviteAcceptCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, NO, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSInteger gid = [groupID longLongValue];
    if (gid <= 0) {
        if (completion) completion(nil, NO, ZCMakeError(ZCChatServiceErrorInvalidInput, @"群聊信息无效"));
        return;
    }
    [self postAction:@"group_invite_accept" params:@{@"group_id": @(gid)} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, NO, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        if ([data[@"already"] boolValue]) {
            if (completion) completion(nil, YES, nil);
            return;
        }
        ZCContact *group = nil;
        NSDictionary *groupDict = [data[@"group"] isKindOfClass:[NSDictionary class]] ? data[@"group"] : nil;
        if (groupDict) group = [self contactFromGroupDictionary:groupDict];
        if (group) {
            group.isMember = YES;
            if (group.role.length == 0) group.role = @"member";
            self.contactsByID[group.userID] = group;
            [self applyPinMuteMapsToContact:group];
            [self sortContactsAndNotify:YES];
        } else {
            [self fetchContactsWithCompletion:nil];
        }
        if (completion) completion(group, NO, nil);
    }];
}

- (void)toggleGroupAllowAllJoinWithID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSInteger gid = [groupID longLongValue];
    [self postAction:@"toggle_allow_all_join" params:@{@"group_id": @(gid)} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        ZCContact *group = self.contactsByID[ZCGroupChatKey(groupID)];
        if (group) {
            group.allowAllJoin = [data[@"allow_all_join"] boolValue];
            [self notifyContactsChanged];
        }
        if (completion) completion(nil);
    }];
}

- (void)togglePinChatWithPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion {
    [self toggleChatFlag:@"pin" forPeerID:peerID completion:completion];
}

- (void)toggleMuteChatWithPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion {
    [self toggleChatFlag:@"mute" forPeerID:peerID completion:completion];
}

- (void)toggleChatFlag:(NSString *)kind forPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *chatType = ZCIsGroupChatKey(peerID) ? @"group" : @"private";
    NSString *chatIDString = ZCChatIDFromKey(peerID);
    if (chatIDString.length == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"会话不存在"));
        return;
    }
    BOOL pin = [kind isEqualToString:@"pin"];
    NSString *action = pin ? @"toggle_pin_chat" : @"toggle_mute_chat";
    [self postAction:action params:@{@"chat_type": chatType, @"chat_id": @([chatIDString longLongValue])} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        NSString *mapKey = [self pinMuteMapKeyForPeerID:peerID];
        ZCContact *contact = self.contactsByID[peerID];
        if (pin) {
            BOOL pinned = [data[@"pinned"] boolValue];
            if (pinned) self.pinnedChats[mapKey] = @{@"pinned_at": ZCChatTimeString([NSDate date])};
            else [self.pinnedChats removeObjectForKey:mapKey];
            if (contact) {
                contact.pinned = pinned;
                contact.pinnedAt = pinned ? ZCChatTimeString([NSDate date]) : nil;
            }
        } else {
            BOOL muted = [data[@"muted"] boolValue];
            if (muted) self.mutedChats[mapKey] = @{@"muted_at": ZCChatTimeString([NSDate date])};
            else [self.mutedChats removeObjectForKey:mapKey];
            if (contact) contact.muted = muted;
        }
        [self sortContactsAndNotify:YES];
        if (completion) completion(nil);
    }];
}

- (void)reportMessageWithID:(NSString *)messageID chatType:(NSString *)chatType reason:(NSString *)reason completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSInteger mid = [messageID longLongValue];
    if (mid <= 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"该消息暂不能举报"));
        return;
    }
    NSString *trimmedReason = [reason ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmedReason.length > 100) trimmedReason = [trimmedReason substringToIndex:100];
    NSString *type = [chatType isEqualToString:@"group"] ? @"group" : @"private";
    [self postAction:@"report_message" params:@{@"chat_type": type, @"msg_id": @(mid), @"reason": trimmedReason} completion:^(NSDictionary *response, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)transcodeVoiceWithURL:(NSString *)voiceURL completion:(ZCVoiceTranscodeCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (voiceURL.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"语音地址无效"));
        return;
    }
    [self postAction:@"voice_transcode" params:@{@"url": voiceURL} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        NSString *newURL = ZCStringValue(data[@"url"]);
        if (newURL.length == 0) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorServer, @"语音格式转换失败"));
            return;
        }
        if (completion) completion(newURL, nil);
    }];
}

- (void)uploadMiniAppLogoData:(NSData *)jpegData rid:(NSString *)rid completion:(ZCMiniAppLogoCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (jpegData.length == 0 || rid.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"Logo 图片无效"));
        return;
    }
    [self postMultipartAction:@"miniapp_logo"
                       params:@{@"rid": rid}
                    fileField:@"logo"
                     fileName:@"logo.jpg"
                     mimeType:@"image/jpeg"
                     fileData:jpegData
                   completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        NSString *logo = ZCStringValue(data[@"logo"]);
        if (completion) completion(logo, nil);
    }];
}

- (void)extendCarePushesWithCompletion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"extend_care_pushes" params:@{} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        if (data[@"carePushes"] != nil) self.carePushCount = [data[@"carePushes"] integerValue];
        if (data[@"balance"] != nil) self.zPointsBalance = [data[@"balance"] integerValue];
        if (completion) completion(nil);
    }];
}

- (void)miniAppSharedGetWithRID:(NSString *)rid completion:(ZCMiniAppSharedCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"miniapp_shared_get" params:@{@"rid": rid ?: @""} notifyAuthFailure:NO completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *outer = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        if (outer[@"success"] != nil && ![outer[@"success"] boolValue]) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorServer, ZCStringValue(outer[@"msg"]).length > 0 ? ZCStringValue(outer[@"msg"]) : @"共享数据读取失败"));
            return;
        }
        // 兼容 response.data.data（代理包装）与 response.data 直接为键值表两种返回结构。
        NSDictionary *store = [outer[@"data"] isKindOfClass:[NSDictionary class]] ? outer[@"data"] : nil;
        if (!store && outer) {
            NSMutableDictionary *flat = [outer mutableCopy];
            [flat removeObjectForKey:@"success"];
            [flat removeObjectForKey:@"msg"];
            store = flat;
        }
        if (completion) completion(store ?: @{}, nil);
    }];
}

- (void)miniAppSharedWithRID:(NSString *)rid op:(NSString *)op key:(NSString *)key value:(NSString *)value setJSON:(NSString *)setJSON removeJSON:(NSString *)removeJSON completion:(ZCMiniAppSharedCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSMutableDictionary *params = [NSMutableDictionary dictionaryWithDictionary:@{@"rid": rid ?: @"", @"op": op ?: @""}];
    if ([op isEqualToString:@"set"]) {
        params[@"key"] = key ?: @"";
        params[@"value"] = value ?: @"";
    } else if ([op isEqualToString:@"remove"]) {
        params[@"key"] = key ?: @"";
    } else if ([op isEqualToString:@"patch"]) {
        params[@"set"] = setJSON ?: @"{}";
        params[@"remove"] = removeJSON ?: @"[]";
    }
    [self postAction:@"miniapp_shared" params:params notifyAuthFailure:NO completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(nil, error);
            return;
        }
        NSDictionary *outer = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        if (outer[@"success"] != nil && ![outer[@"success"] boolValue]) {
            if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorServer, ZCStringValue(outer[@"msg"]).length > 0 ? ZCStringValue(outer[@"msg"]) : @"共享数据保存失败"));
            return;
        }
        NSDictionary *store = [outer[@"data"] isKindOfClass:[NSDictionary class]] ? outer[@"data"] : nil;
        if (!store && outer) {
            NSMutableDictionary *flat = [outer mutableCopy];
            [flat removeObjectForKey:@"success"];
            [flat removeObjectForKey:@"msg"];
            store = flat;
        }
        if (completion) completion(store ?: @{}, nil);
    }];
}

- (void)checkSpecialCareForMessage:(ZCMessage *)message contact:(ZCContact *)contact {
    if (self.syncing || message.fromID.length == 0) return;
    if (!ZCIsSpecialCareUserForAccount(message.fromID, self.currentUserID)) return;
    if (message.createdAt && [[NSDate date] timeIntervalSinceDate:message.createdAt] > 120.0) return;
    if (message.messageID.length > 0) {
        if ([self.careSeenMessageIDs containsObject:message.messageID]) return;
        [self.careSeenMessageIDs addObject:message.messageID];
        if (self.careSeenMessageIDs.count > 300) [self.careSeenMessageIDs removeAllObjects];
    }
    NSString *name = contact.displayName.length > 0 ? contact.displayName :
        (message.senderName.length > 0 ? message.senderName : [NSString stringWithFormat:@"用户%@", message.fromID]);
    [self consumeCarePushThenAlertForUID:message.fromID name:name];
}

- (void)consumeCarePushThenAlertForUID:(NSString *)uid name:(NSString *)name {
    [self postAction:@"consume_care_push" params:@{} completion:^(NSDictionary *response, NSError *error) {
        if (error || !response) {
            [self postSpecialCareAlertForUID:uid name:name];
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : @{};
        if (data[@"carePushes"] != nil) self.carePushCount = [data[@"carePushes"] integerValue];
        if (data[@"balance"] != nil) self.zPointsBalance = [data[@"balance"] integerValue];
        if (![data[@"needExtend"] boolValue]) {
            [self postSpecialCareAlertForUID:uid name:name];
            return;
        }
        NSInteger cost = data[@"careCost"] != nil ? [data[@"careCost"] integerValue] : 0;
        if (cost < 0 || data[@"careCost"] == nil) cost = self.careExtendCost > 0 ? self.careExtendCost : 30;
        NSInteger balance = data[@"balance"] != nil ? [data[@"balance"] integerValue] : self.zPointsBalance;
        if (balance < cost) {
            NSString *tip = [NSString stringWithFormat:@"特别关心次数已用完，Z积分不足 %ld，本条提醒不再弹出", (long)cost];
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:ZCServiceNoticeNotification
                                                                    object:self
                                                                  userInfo:@{ZCErrorMessageKey: tip}];
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:ZCSpecialCareExtendPromptNotification
                                                                object:self
                                                              userInfo:@{@"uid": uid, @"name": name, @"cost": @(cost), @"balance": @(balance)}];
        });
    }];
}

- (void)postSpecialCareAlertForUID:(NSString *)uid name:(NSString *)name {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:ZCSpecialCareAlertNotification
                                                            object:self
                                                          userInfo:@{@"uid": uid ?: @"", @"name": name ?: @""}];
    });
}

#pragma mark - 官方同步：群可被发现/推荐、新人礼包、删除聊天记录协商

- (BOOL)groupSearchableForGroupID:(NSString *)groupID {
    id raw = self.groupSearchableMap[ZCStringValue(groupID)];
    return raw ? [raw boolValue] : YES;
}

- (BOOL)groupRecommendedForGroupID:(NSString *)groupID {
    return [self.groupRecMap[ZCStringValue(groupID)] boolValue];
}

- (void)setGroupSearchable:(BOOL)searchable groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    NSInteger gid = [groupID longLongValue];
    if (!self.loggedIn || gid <= 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"群聊不存在"));
        return;
    }
    [self postAction:@"set_group_searchable" params:@{@"group_id": @(gid), @"enabled": @(searchable ? 1 : 0)} completion:^(NSDictionary *response, NSError *error) {
        if (!error) {
            if (!self.groupSearchableMap) self.groupSearchableMap = [NSMutableDictionary dictionary];
            self.groupSearchableMap[ZCStringValue(@(gid))] = @(searchable);
            [self notifyContactsChanged];
        }
        if (completion) completion(error);
    }];
}

- (void)setGroupRecommendAction:(NSString *)op groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    NSInteger gid = [groupID longLongValue];
    if (!self.loggedIn || gid <= 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"群聊不存在"));
        return;
    }
    BOOL cancel = [op isEqualToString:@"cancel"];
    NSString *action = cancel ? @"cancel_group_recommend" : @"set_group_recommend";
    [self postAction:action params:@{@"group_id": @(gid)} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        if (!self.groupRecMap) self.groupRecMap = [NSMutableDictionary dictionary];
        self.groupRecMap[ZCStringValue(@(gid))] = @(cancel ? 0 : 1);
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        if ([data[@"balance"] isKindOfClass:[NSNumber class]]) self.zPointsBalance = [data[@"balance"] integerValue];
        [self notifyContactsChanged];
        if (completion) completion(nil);
    }];
}

- (void)claimNewbieGiftWithCompletion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"claim_newbie_gift" params:@{} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        self.giftPending = 0;
        self.giftClaimed = 1;
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        if ([data[@"giftPoints"] isKindOfClass:[NSNumber class]]) self.giftPoints = [data[@"giftPoints"] integerValue];
        if ([data[@"balance"] isKindOfClass:[NSNumber class]]) self.zPointsBalance = [data[@"balance"] integerValue];
        [self notifyContactsChanged];
        if (completion) completion(nil);
    }];
}

- (void)dismissNewbieGiftWithCompletion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self postAction:@"dismiss_newbie_gift" params:@{} completion:^(NSDictionary *response, NSError *error) {
        if (!error) {
            self.giftPending = 0;
            [self notifyContactsChanged];
        }
        if (completion) completion(error);
    }];
}

- (void)applyChatDeleteStateWithCardID:(long long)cardID state:(NSString *)state peerID:(NSString *)peerID {
    if (peerID.length == 0 || ZCIsGroupChatKey(peerID)) return;
    NSString *safeState = [state isEqualToString:@"done"] || [state isEqualToString:@"refused"] ||
                          [state isEqualToString:@"canceled"] ? state : @"pending";
    if (cardID > 0) {
        [self.store applyChatDeleteCardID:cardID state:safeState forPeer:peerID];
    }
    ZCContact *contact = self.contactsByID[peerID];
    if (contact) {
        if ([safeState isEqualToString:@"done"]) contact.lastMessage = @"[聊天记录已删除]";
        else if ([safeState isEqualToString:@"refused"]) contact.lastMessage = @"[删除聊天记录] 对方已拒绝";
        else contact.lastMessage = @"[删除聊天记录]";
    }
    [self sortContactsAndNotify:YES];
    [self notifyMessagesChangedForPeer:peerID];
}

- (void)requestChatDeleteWithPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion {
    NSString *pid = ZCStringValue(peerID);
    if (!self.loggedIn || pid.length == 0 || ZCIsGroupChatKey(pid)) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"仅私聊支持删除聊天记录"));
        return;
    }
    [self postAction:@"chat_delete_request" params:@{@"peer_id": pid} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        if ([data[@"message"] isKindOfClass:[NSDictionary class]]) {
            ZCMessage *cardMessage = [self messageFromOfficialDictionary:data[@"message"]];
            if (cardMessage.text.length > 0) {
                if (!cardMessage.toID.length) cardMessage.toID = pid;
                [self.store upsertMessage:cardMessage forPeer:pid];
                ZCContact *contact = self.contactsByID[pid];
                if (contact) {
                    [self updateContact:contact withMessage:cardMessage];
                    contact.lastMessage = @"[删除聊天记录]";
                }
                [self sortContactsAndNotify:YES];
            }
        }
        [self notifyMessagesChangedForPeer:pid];
        if (completion) completion(nil);
    }];
}

- (void)respondChatDeleteWithMessageID:(NSString *)messageID accept:(BOOL)accept completion:(ZCErrorCompletion)completion {
    NSString *mid = ZCStringValue(messageID);
    if (!self.loggedIn || [mid longLongValue] <= 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"请求卡片不存在"));
        return;
    }
    [self postAction:@"chat_delete_confirm" params:@{@"msg_id": @([mid longLongValue]), @"accept": @(accept ? 1 : 0)} completion:^(NSDictionary *response, NSError *error) {
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSDictionary *data = [response[@"data"] isKindOfClass:[NSDictionary class]] ? response[@"data"] : nil;
        long long cardID = data[@"card_id"] ? [data[@"card_id"] longLongValue] : [mid longLongValue];
        NSString *state = ZCStringValue(data[@"state"]);
        if (state.length == 0) state = accept ? @"done" : @"refused";
        NSString *pid = ZCStringValue(data[@"peer_id"]);
        if (pid.length == 0) {
            ZCMessage *existing = [self messageForCardID:cardID];
            pid = existing ? (existing.toID.length > 0 && ![existing.toID isEqualToString:self.currentUserID] ? existing.toID : existing.fromID) : nil;
        }
        [self applyChatDeleteStateWithCardID:cardID state:state peerID:pid];
        if (completion) completion(nil);
    }];
}

- (ZCMessage *)messageForCardID:(long long)cardID {
    if (cardID <= 0) return nil;
    for (ZCContact *contact in self.contacts) {
        if (![contact isKindOfClass:[ZCContact class]] || ZCIsGroupChatKey(contact.userID)) continue;
        for (ZCMessage *m in [self.store messagesForPeer:contact.userID]) {
            if ([m.messageID longLongValue] == cardID) return m;
        }
    }
    return nil;
}

@end
