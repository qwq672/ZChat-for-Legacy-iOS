#import <Foundation/Foundation.h>
#import "ZCChatService.h"

extern NSString * const ZCChatClientDidChangeAccountNotification;
extern NSString * const ZCChatClientSessionExpiredNotification;

@interface ZCChatClient : NSObject

@property (nonatomic, strong, readonly) id<ZCChatService> service;
@property (nonatomic, copy, readonly) NSString *mode;

+ (instancetype)sharedClient;

- (BOOL)hasSavedSession;
- (void)restoreSessionWithCompletion:(ZCErrorCompletion)completion;
- (void)loginOnlineWithUsername:(NSString *)username
                       password:(NSString *)password
                       remember:(BOOL)remember
                     completion:(ZCErrorCompletion)completion;
- (void)loginOfflineWithUsername:(NSString *)username completion:(ZCErrorCompletion)completion;
- (void)logoutWithCompletion:(ZCErrorCompletion)completion;

@end
