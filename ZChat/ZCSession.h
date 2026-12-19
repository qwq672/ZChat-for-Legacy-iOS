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

- (void)saveOfflineUsername:(NSString *)username userID:(NSString *)userID;
- (void)saveOnlineUsername:(NSString *)username userID:(NSString *)userID remember:(BOOL)remember;
- (void)saveOfficialCookies;
- (void)restoreOfficialCookies;
- (BOOL)hasSavedOnlineCookies;
- (void)clearOfficialCookies;
- (void)clearSession;

@end
