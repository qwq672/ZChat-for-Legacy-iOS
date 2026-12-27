#import <Foundation/Foundation.h>
#import "ZCMessage.h"

extern NSString * const ZCStoreDidLoadNotification;

@interface ZCStore : NSObject

- (instancetype)initWithAccountKey:(NSString *)accountKey;

- (NSArray *)messagesForPeer:(NSString *)peerID;
- (ZCMessage *)lastMessageForPeer:(NSString *)peerID;
- (ZCMessage *)messageForPeer:(NSString *)peerID clientSeq:(NSInteger)clientSeq;

// Merges by non-temporary messageID or clientSeq; returns the stored message.
- (ZCMessage *)upsertMessage:(ZCMessage *)message forPeer:(NSString *)peerID;
// Inserts a fetched page with one sort and one persistence snapshot in total.
- (void)upsertMessages:(NSArray *)messages forPeer:(NSString *)peerID;

// Finds a message by its server ID across all peers and marks it recalled.
// Returns the peer ID that owned the message, or nil if not found.
- (NSString *)markMessageRecalledWithID:(NSString *)messageID;

// 更新聊天记录删除卡片状态；state=done 时同步删除卡片 ID 之前的本地历史。
- (void)applyChatDeleteCardID:(long long)cardID state:(NSString *)state forPeer:(NSString *)peerID;

// Removes a locally failed message from the given peer's history.
- (BOOL)deleteFailedMessageWithID:(NSString *)messageID forPeer:(NSString *)peerID;

@end
