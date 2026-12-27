#import <Foundation/Foundation.h>
#import "ZCChatService.h"

@interface ZCRemoteService : NSObject <ZCChatService>
// 使用磁盘上的轻量 initialData 快照先建立离线主界面；不会设置 loggedIn。
- (void)prepareOfflineSessionForColdStart;
@end
