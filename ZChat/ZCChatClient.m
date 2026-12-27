#import "ZCChatClient.h"
#import "ZCUtil.h"
#import "ZCSession.h"
#import "ZCMockService.h"
#import "ZCRemoteService.h"
#import "ZCBootTrace.h"

NSString * const ZCChatClientDidChangeAccountNotification = @"ZCChatClientDidChangeAccount";
NSString * const ZCChatClientSessionExpiredNotification = @"ZCChatClientSessionExpired";

@interface ZCChatClient ()
@property (nonatomic, strong, readwrite) id<ZCChatService> service;
@property (nonatomic, copy, readwrite) NSString *mode;
@end

@implementation ZCChatClient

+ (instancetype)sharedClient {
    static ZCChatClient *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ZCChatClient alloc] init];
    });
    return instance;
}

- (void)setActiveService:(id<ZCChatService>)service mode:(NSString *)mode {
    if (self.service != service && self.service != nil) {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:ZCServiceSessionDidExpireNotification object:self.service];
    }
    self.service = service;
    self.mode = mode;
    if (service) {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:ZCServiceSessionDidExpireNotification object:service];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleServiceSessionExpired:)
                                                     name:ZCServiceSessionDidExpireNotification
                                                   object:service];
    }
}

- (BOOL)hasSavedSession {
    ZCSession *session = [ZCSession sharedSession];
    NSString *mode = [session mode];
    if ([mode isEqualToString:ZCModeOffline]) {
        return [session offlineUsername].length > 0 && [session offlineUserID].length > 0;
    }
    if ([mode isEqualToString:ZCModeOnline]) {
        return [session hasSavedOnlineCookies];
    }
    return NO;
}

- (void)restoreSessionWithCompletion:(ZCErrorCompletion)completion {
    ZCSession *session = [ZCSession sharedSession];
    NSString *mode = [session mode];
    if ([mode isEqualToString:ZCModeOffline]) {
        NSString *username = [session offlineUsername];
        NSString *userID = [session offlineUserID];
        if (username.length == 0 || userID.length == 0) {
            if (completion) completion(nil);
            return;
        }
        ZCEventTrace(@"client_restore_offline_begin");
        ZCMockService *service = [[ZCMockService alloc] initWithUsername:username userID:userID];
        [service resumeWithCompletion:^(NSDictionary *userInfo, NSError *error) {
            ZCEventTrace(@"client_restore_offline_done");
            if (error) {
                if (completion) completion(error);
                return;
            }
            [self setActiveService:service mode:ZCModeOffline];
            [[NSNotificationCenter defaultCenter] postNotificationName:ZCChatClientDidChangeAccountNotification object:self];
            if (completion) completion(nil);
        }];
        return;
    }
    if ([mode isEqualToString:ZCModeOnline]) {
        if (![session hasSavedOnlineCookies]) {
            if (completion) completion(nil);
            return;
        }
        ZCEventTrace(@"client_restore_online_begin");
        ZCRemoteService *service = [[ZCRemoteService alloc] init];
        // 先把本地身份/离线快照放进同一个 service 并进入主界面；联网恢复在后台进行，
        // 不让断网或慢网阻塞冷启动，也不再弹「自动登录失败」打断浏览。
        [service prepareOfflineSessionForColdStart];
        [self setActiveService:service mode:ZCModeOnline];
        [[NSNotificationCenter defaultCenter] postNotificationName:ZCChatClientDidChangeAccountNotification object:self];
        if (completion) completion(nil);
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        [service resumeWithCompletion:^(NSDictionary *userInfo, NSError *error) {
            ZCEventTrace(error ? @"client_restore_online_error" : @"client_restore_online_done");
            ZCChatClient *strongSelf = [weakSelf object];
            (void)strongSelf;
            // 连续两次全新 CSRF 均确认 Auth 时，service 会发 sessionDidExpire 通知，
            // 由 handleServiceSessionExpired: 统一清理并回登录页；网络错误会继续后台重试。
        }];
        return;
    }
    if (completion) completion(nil);
}

- (void)loginOnlineWithUsername:(NSString *)username
                       password:(NSString *)password
                       remember:(BOOL)remember
                     completion:(ZCErrorCompletion)completion {
    ZCEventTrace(@"client_login_online_begin");
    [self discardExistingServiceForManualLogin];
    ZCRemoteService *service = [[ZCRemoteService alloc] init];
    [service loginWithUsername:username password:password remember:remember completion:^(NSDictionary *userInfo, NSError *error) {
        ZCEventTrace(@"client_login_online_done");
        if (error) {
            if (completion) completion(error);
            return;
        }
        [self setActiveService:service mode:ZCModeOnline];
        [[NSNotificationCenter defaultCenter] postNotificationName:ZCChatClientDidChangeAccountNotification object:self];
        if (completion) completion(nil);
    }];
}

- (void)loginOfflineWithUsername:(NSString *)username completion:(ZCErrorCompletion)completion {
    ZCEventTrace(@"client_login_offline_begin");
    [self discardExistingServiceForManualLogin];
    ZCMockService *service = [[ZCMockService alloc] init];
    [service loginWithUsername:username password:@"" remember:YES completion:^(NSDictionary *userInfo, NSError *error) {
        ZCEventTrace(@"client_login_offline_done");
        if (error) {
            if (completion) completion(error);
            return;
        }
        NSString *uid = ZCStringValue(userInfo[@"uid"]);
        NSString *name = ZCStringValue(userInfo[@"username"]);
        [[ZCSession sharedSession] saveOfflineUsername:name userID:uid];
        [self setActiveService:service mode:ZCModeOffline];
        [[NSNotificationCenter defaultCenter] postNotificationName:ZCChatClientDidChangeAccountNotification object:self];
        if (completion) completion(nil);
    }];
}

// 手动登录前停掉旧 service 的后台恢复与 Cookie 写入，防止新旧会话并发互踩。
- (void)discardExistingServiceForManualLogin {
    id<ZCChatService> old = self.service;
    if (!old) return;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:ZCServiceSessionDidExpireNotification object:old];
    [old logoutWithCompletion:nil];
    [[ZCSession sharedSession] clearSession];
    self.service = nil;
    self.mode = nil;
}

- (void)logoutWithCompletion:(ZCErrorCompletion)completion {
    id<ZCChatService> current = self.service;
    void (^finish)(NSError *) = ^(NSError *error) {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:ZCServiceSessionDidExpireNotification object:current];
        self.service = nil;
        self.mode = nil;
        [[ZCSession sharedSession] clearSession];
        [[NSNotificationCenter defaultCenter] postNotificationName:ZCChatClientDidChangeAccountNotification object:self];
        if (completion) completion(error);
    };
    if (current) {
        [current logoutWithCompletion:finish];
    } else {
        finish(nil);
    }
}

- (void)handleServiceSessionExpired:(NSNotification *)notification {
    if (notification.object && notification.object != self.service) return;
    NSString *message = ZCStringValue(notification.userInfo[ZCErrorMessageKey]);
    id<ZCChatService> old = self.service;
    if (old) {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:ZCServiceSessionDidExpireNotification object:old];
        [old logoutWithCompletion:nil];
    }
    self.service = nil;
    self.mode = nil;
    [[ZCSession sharedSession] clearSession];
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCChatClientDidChangeAccountNotification object:self];
    NSDictionary *info = message.length > 0 ? @{ZCErrorMessageKey: message} : nil;
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCChatClientSessionExpiredNotification object:self userInfo:info];
}

@end
