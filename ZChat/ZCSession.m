#import "ZCSession.h"

NSString * const ZCModeOffline = @"offline";
NSString * const ZCModeOnline = @"online";

static NSString * const kModeKey = @"zc.mode";
static NSString * const kOfflineUsernameKey = @"zc.offline.username";
static NSString * const kOfflineUserIDKey = @"zc.offline.uid";
static NSString * const kOnlineUsernameKey = @"zc.online.username";
static NSString * const kOnlineUserIDKey = @"zc.online.uid";
static NSString * const kOnlineRememberKey = @"zc.online.remember";
static NSString * const kOnlineCookiesKey = @"zc.online.cookies";
static NSString * const kOnlineCSRFTokenKey = @"zc.online.csrfToken";

@implementation ZCSession

+ (instancetype)sharedSession {
    static ZCSession *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ZCSession alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [[NSHTTPCookieStorage sharedHTTPCookieStorage] setCookieAcceptPolicy:NSHTTPCookieAcceptPolicyAlways];
    }
    return self;
}

- (NSString *)mode {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kModeKey];
}

- (NSString *)offlineUsername {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kOfflineUsernameKey];
}

- (NSString *)offlineUserID {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kOfflineUserIDKey];
}

- (NSString *)onlineUsername {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kOnlineUsernameKey];
}

- (NSString *)onlineUserID {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kOnlineUserIDKey];
}

- (BOOL)onlineRemember {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:kOnlineRememberKey] == nil) {
        return YES;
    }
    return [defaults boolForKey:kOnlineRememberKey];
}

- (NSString *)onlineCSRFToken {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kOnlineCSRFTokenKey];
}

- (void)setOnlineCSRFToken:(NSString *)token {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (token.length > 0) [defaults setObject:token forKey:kOnlineCSRFTokenKey];
    else [defaults removeObjectForKey:kOnlineCSRFTokenKey];
}

- (void)saveOfflineUsername:(NSString *)username userID:(NSString *)userID {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:ZCModeOffline forKey:kModeKey];
    [defaults setObject:username ?: @"" forKey:kOfflineUsernameKey];
    [defaults setObject:userID ?: @"" forKey:kOfflineUserIDKey];
    [defaults synchronize];
}

- (void)saveOnlineUsername:(NSString *)username userID:(NSString *)userID remember:(BOOL)remember {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:ZCModeOnline forKey:kModeKey];
    [defaults setObject:username ?: @"" forKey:kOnlineUsernameKey];
    [defaults setObject:userID ?: @"" forKey:kOnlineUserIDKey];
    [defaults setBool:remember forKey:kOnlineRememberKey];
    [defaults synchronize];
}

- (void)updateOfflineUsername:(NSString *)username {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:username ?: @"" forKey:kOfflineUsernameKey];
    [defaults synchronize];
}

- (void)updateOnlineUsername:(NSString *)username {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:username ?: @"" forKey:kOnlineUsernameKey];
    [defaults synchronize];
}

- (NSArray *)officialCookies {
    NSMutableArray *result = [NSMutableArray array];
    NSHTTPCookieStorage *storage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    @synchronized (storage) {
        for (NSHTTPCookie *cookie in [storage cookies]) {
            NSString *domain = cookie.domain.lowercaseString ?: @"";
            if (![domain hasSuffix:@"appdoge.cn"]) {
                continue;
            }
            NSDate *expires = cookie.expiresDate;
            if (expires && [expires timeIntervalSinceNow] <= 0) {
                continue;
            }
            [result addObject:cookie];
        }
    }
    return result;
}

- (void)saveOfficialCookies {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (![self onlineRemember]) {
        [defaults removeObjectForKey:kOnlineCookiesKey];
        [defaults synchronize];
        return;
    }
    NSArray *cookies = [self officialCookies];
    NSMutableArray *properties = [NSMutableArray arrayWithCapacity:cookies.count];
    for (NSHTTPCookie *cookie in cookies) {
        NSDictionary *props = [cookie properties];
        NSMutableDictionary *safe = [NSMutableDictionary dictionaryWithCapacity:props.count];
        for (id key in props) {
            id value = props[key];
            if ([value isKindOfClass:[NSString class]] || [value isKindOfClass:[NSNumber class]] ||
                [value isKindOfClass:[NSDate class]] || [value isKindOfClass:[NSData class]]) {
                safe[key] = value;
            } else if ([value isKindOfClass:[NSURL class]]) {
                safe[key] = [(NSURL *)value absoluteString];
            }
        }
        if (safe.count > 0) {
            [properties addObject:safe];
        }
    }
    [defaults setObject:properties forKey:kOnlineCookiesKey];
    [defaults synchronize];
}

- (void)restoreOfficialCookies {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (![self onlineRemember]) {
        [defaults removeObjectForKey:kOnlineCookiesKey];
        [defaults synchronize];
        return;
    }
    NSArray *propertiesList = [defaults arrayForKey:kOnlineCookiesKey];
    if (propertiesList.count == 0) {
        return;
    }
    NSHTTPCookieStorage *storage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    @synchronized (storage) {
        for (NSDictionary *props in propertiesList) {
            if (![props isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            NSMutableDictionary *mutableProps = [props mutableCopy];
            id origin = mutableProps[NSHTTPCookieOriginURL];
            if ([origin isKindOfClass:[NSString class]]) {
                NSURL *originURL = [NSURL URLWithString:(NSString *)origin];
                if (originURL) mutableProps[NSHTTPCookieOriginURL] = originURL;
            }
            NSHTTPCookie *cookie = [NSHTTPCookie cookieWithProperties:mutableProps];
            if (cookie) {
                NSDate *expires = cookie.expiresDate;
                if (expires && [expires timeIntervalSinceNow] <= 0) {
                    continue;
                }
                [storage setCookie:cookie];
            }
        }
    }
}

- (BOOL)hasSavedOnlineCookies {
    NSArray *propertiesList = [[NSUserDefaults standardUserDefaults] arrayForKey:kOnlineCookiesKey];
    return propertiesList.count > 0;
}

- (void)clearOfficialCookies {
    NSHTTPCookieStorage *storage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    @synchronized (storage) {
        for (NSHTTPCookie *cookie in [[storage cookies] copy]) {
            NSString *domain = cookie.domain.lowercaseString ?: @"";
            if ([domain hasSuffix:@"appdoge.cn"]) {
                [storage deleteCookie:cookie];
            }
        }
    }
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kOnlineCookiesKey];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kOnlineCSRFTokenKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)clearSession {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removeObjectForKey:kModeKey];
    [defaults removeObjectForKey:kOfflineUsernameKey];
    [defaults removeObjectForKey:kOfflineUserIDKey];
    [defaults removeObjectForKey:kOnlineUsernameKey];
    [defaults removeObjectForKey:kOnlineUserIDKey];
    [defaults removeObjectForKey:kOnlineRememberKey];
    [defaults synchronize];
    [self clearOfficialCookies];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kOnlineCSRFTokenKey];
}

@end
