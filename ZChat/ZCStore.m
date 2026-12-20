#import "ZCStore.h"

@interface ZCStore ()
@property (nonatomic, copy) NSString *filePath;
@property (nonatomic, strong) NSMutableDictionary *messagesByPeer;
@end

@implementation ZCStore

- (instancetype)initWithAccountKey:(NSString *)accountKey {
    self = [super init];
    if (self) {
        _messagesByPeer = [NSMutableDictionary dictionary];
        NSArray *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *docDir = documents.count > 0 ? documents[0] : NSTemporaryDirectory();
        NSString *safeKey = accountKey.length > 0 ? accountKey : @"default";
        NSString *dir = [[docDir stringByAppendingPathComponent:@"ZChat"] stringByAppendingPathComponent:safeKey];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSError *dirError = nil;
        if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&dirError]) {
            // The directory already exists or cannot be created; writes will fail silently.
        }
        _filePath = [dir stringByAppendingPathComponent:@"messages.json"];
        [self load];
    }
    return self;
}

- (void)load {
    NSData *data = [NSData dataWithContentsOfFile:self.filePath];
    if (data.length == 0) {
        return;
    }
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![root isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSDictionary *dict = (NSDictionary *)root;
    for (NSString *peerID in dict) {
        id rawList = dict[peerID];
        if (![rawList isKindOfClass:[NSArray class]]) {
            continue;
        }
        NSMutableArray *list = [NSMutableArray array];
        for (id rawMessage in (NSArray *)rawList) {
            ZCMessage *message = [ZCMessage messageWithDictionary:rawMessage];
            if (message.pending) {
                message.pending = NO;
                message.failed = YES;
            }
            [list addObject:message];
        }
        [self sortMessages:list];
        self.messagesByPeer[peerID] = list;
    }
}

- (void)sortMessages:(NSMutableArray *)list {
    [list sortUsingComparator:^NSComparisonResult(ZCMessage *a, ZCMessage *b) {
        NSTimeInterval ta = a.createdAt ? [a.createdAt timeIntervalSince1970] : 0;
        NSTimeInterval tb = b.createdAt ? [b.createdAt timeIntervalSince1970] : 0;
        if (ta < tb) {
            return NSOrderedAscending;
        }
        if (ta > tb) {
            return NSOrderedDescending;
        }
        return [a.messageID compare:b.messageID];
    }];
}

- (BOOL)save {
    NSMutableDictionary *root = [NSMutableDictionary dictionaryWithCapacity:self.messagesByPeer.count];
    for (NSString *peerID in self.messagesByPeer) {
        NSArray *list = self.messagesByPeer[peerID];
        NSMutableArray *rawList = [NSMutableArray arrayWithCapacity:list.count];
        for (ZCMessage *message in list) {
            [rawList addObject:[message dictionaryValue]];
        }
        root[peerID] = rawList;
    }
    NSData *data = nil;
    if ([NSJSONSerialization isValidJSONObject:root]) {
        data = [NSJSONSerialization dataWithJSONObject:root options:0 error:NULL];
    }
    if (!data) {
        return NO;
    }
    return [data writeToFile:self.filePath options:NSDataWritingAtomic error:NULL];
}

- (NSArray *)messagesForPeer:(NSString *)peerID {
    if (peerID.length == 0) {
        return @[];
    }
    NSArray *list = self.messagesByPeer[peerID];
    return list ? [list copy] : @[];
}

- (ZCMessage *)lastMessageForPeer:(NSString *)peerID {
    NSArray *list = self.messagesByPeer[peerID];
    return list.lastObject;
}

- (ZCMessage *)messageForPeer:(NSString *)peerID clientSeq:(NSInteger)clientSeq {
    if (clientSeq <= 0) {
        return nil;
    }
    for (ZCMessage *message in self.messagesByPeer[peerID]) {
        if (message.clientSeq == clientSeq) {
            return message;
        }
    }
    return nil;
}

- (ZCMessage *)upsertMessage:(ZCMessage *)incoming forPeer:(NSString *)peerID {
    if (!incoming || peerID.length == 0) {
        return incoming;
    }
    NSMutableArray *list = self.messagesByPeer[peerID];
    if (!list) {
        list = [NSMutableArray array];
        self.messagesByPeer[peerID] = list;
    }

    ZCMessage *existing = nil;
    BOOL incomingHasServerID = incoming.messageID.length > 0 && ![incoming.messageID hasPrefix:@"local-"];
    if (incomingHasServerID) {
        for (ZCMessage *message in list) {
            if ([message.messageID isEqualToString:incoming.messageID]) {
                existing = message;
                break;
            }
        }
    }
    if (!existing && incoming.clientSeq > 0) {
        for (ZCMessage *message in list) {
            if (message.clientSeq == incoming.clientSeq) {
                existing = message;
                break;
            }
        }
    }
    if (!existing && !incomingHasServerID && incoming.messageID.length > 0) {
        for (ZCMessage *message in list) {
            if ([message.messageID isEqualToString:incoming.messageID]) {
                existing = message;
                break;
            }
        }
    }

    if (existing) {
        if (incomingHasServerID) {
            existing.messageID = incoming.messageID;
        }
        if (incoming.clientSeq > 0) {
            existing.clientSeq = incoming.clientSeq;
        }
        if (incoming.fromID.length > 0) {
            existing.fromID = incoming.fromID;
        }
        if (incoming.toID.length > 0) {
            existing.toID = incoming.toID;
        }
        if (incoming.senderName.length > 0) {
            existing.senderName = incoming.senderName;
        }
        if (incoming.senderAvatar.length > 0) {
            existing.senderAvatar = incoming.senderAvatar;
        }
        existing.text = incoming.text ?: existing.text;
        if (incoming.msgType.length > 0) {
            existing.msgType = incoming.msgType;
        }
        if (incoming.createdAt) {
            existing.createdAt = incoming.createdAt;
        }
        existing.recalled = existing.recalled || incoming.recalled;
        existing.pending = incoming.pending;
        existing.failed = incoming.failed;
    } else {
        existing = incoming;
        [list addObject:existing];
    }
    [self sortMessages:list];
    [self save];
    return existing;
}

- (BOOL)deleteFailedMessageWithID:(NSString *)messageID forPeer:(NSString *)peerID {
    if (messageID.length == 0 || peerID.length == 0) {
        return NO;
    }
    NSMutableArray *list = self.messagesByPeer[peerID];
    NSInteger foundIndex = NSNotFound;
    for (NSInteger i = 0; i < (NSInteger)list.count; i++) {
        ZCMessage *message = list[(NSUInteger)i];
        if ([message.messageID isEqualToString:messageID] && message.failed) {
            foundIndex = i;
            break;
        }
    }
    if (foundIndex == NSNotFound) {
        return NO;
    }
    [list removeObjectAtIndex:(NSUInteger)foundIndex];
    [self save];
    return YES;
}

- (NSString *)markMessageRecalledWithID:(NSString *)messageID {
    if (messageID.length == 0) {
        return nil;
    }
    NSString *foundPeerID = nil;
    for (NSString *peerID in self.messagesByPeer) {
        for (ZCMessage *message in self.messagesByPeer[peerID]) {
            if ([message.messageID isEqualToString:messageID]) {
                message.recalled = YES;
                message.pending = NO;
                message.failed = NO;
                foundPeerID = peerID;
            }
        }
    }
    if (foundPeerID) {
        [self save];
    }
    return foundPeerID;
}

@end
