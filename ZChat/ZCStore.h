#import <Foundation/Foundation.h>
#import "ZCMessage.h"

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

// Removes a locally failed message from the given peer's history.
- (BOOL)deleteFailedMessageWithID:(NSString *)messageID forPeer:(NSString *)peerID;

@end
