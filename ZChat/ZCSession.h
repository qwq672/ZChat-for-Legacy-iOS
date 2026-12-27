#import <Foundation/Foundation.h>

extern NSString * const ZCModeOffline;
extern NSString * const ZCModeOnline;

@interface ZCSession : NSObject

+ (instancetype)sharedSession;

- (NSString *)mode;
- (NSString *)offlineUsername;
- (NSString *)offlineUserID;
- (NSString *)onlineUsername;
- (NSString *)onlineUserID;
- (BOOL)onlineRemember;
- (NSString *)onlineCSRFToken;
- (void)setOnlineCSRFToken:(NSString *)token;

- (void)saveOfflineUsername:(NSString *)username userID:(NSString *)userID;
- (void)saveOnlineUsername:(NSString *)username userID:(NSString *)userID remember:(BOOL)remember;
- (void)updateOfflineUsername:(NSString *)username;
- (void)updateOnlineUsername:(NSString *)username;
- (void)saveOfficialCookies;
- (void)restoreOfficialCookies;
- (BOOL)hasSavedOnlineCookies;
- (void)clearOfficialCookies;
- (void)clearSession;

@end
