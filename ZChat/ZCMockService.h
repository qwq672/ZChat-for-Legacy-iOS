#import <Foundation/Foundation.h>
#import "ZCChatService.h"

@interface ZCMockService : NSObject <ZCChatService>

// Used when resuming a saved offline session.
- (instancetype)initWithUsername:(NSString *)username userID:(NSString *)userID;

@end
