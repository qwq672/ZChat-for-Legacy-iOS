#import "ZCStore.h"
#import "ZCJSON.h"
#import "ZCUtil.h"

@interface ZCStore ()
@property (nonatomic, copy) NSString *filePath;
@property (nonatomic, strong) NSMutableDictionary *messagesByPeer;
@property (nonatomic, strong) NSDictionary *pendingSaveRoot;
@property (nonatomic, assign) BOOL saveScheduled;
@property (nonatomic, assign) dispatch_queue_t saveQueue;
@end

@implementation ZCStore

- (instancetype)initWithAccountKey:(NSString *)accountKey {
    self = [super init];
    if (self) {
        _messagesByPeer = [NSMutableDictionary dictionary];
        _saveQueue = dispatch_queue_create("lat.awa.zchat.store.save", DISPATCH_QUEUE_SERIAL);
        NSArray *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *docDir = documents.count > 0 ? documents[0] : NSTemporaryDirectory();
        NSString *safeKey = [accountKey stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
        if (safeKey.length == 0) safeKey = @"default";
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
    id root = ZCJSONParseData(data);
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
    // Snapshot the mutable model on the caller's (normally main) thread, but
    // serialize and write on one serial queue. Bursts only keep the latest
    // snapshot instead of repeatedly writing the entire history per message.
    NSMutableDictionary *root = [NSMutableDictionary dictionaryWithCapacity:self.messagesByPeer.count];
    for (NSString *peerID in self.messagesByPeer) {
        NSArray *list = self.messagesByPeer[peerID];
        NSMutableArray *rawList = [NSMutableArray arrayWithCapacity:list.count];
        for (ZCMessage *message in list) {
            [rawList addObject:[message dictionaryValue]];
        }
        root[peerID] = rawList;
    }
    @synchronized (self) {
        self.pendingSaveRoot = root;
        if (self.saveScheduled) return YES;
        self.saveScheduled = YES;
    }
    dispatch_async(self.saveQueue, ^{
        for (;;) {
            NSDictionary *snapshot = nil;
            @synchronized (self) {
                snapshot = self.pendingSaveRoot;
                self.pendingSaveRoot = nil;
                if (!snapshot) {
                    self.saveScheduled = NO;
                    break;
                }
            }
            NSData *data = ZCJSONSerializeObject(snapshot);
            if (data) {
                if ([data respondsToSelector:@selector(writeToFile:options:error:)]) {
                    [data writeToFile:self.filePath options:NSDataWritingAtomic error:NULL];
                } else {
                    [data writeToFile:self.filePath atomically:YES];
                }
            }
        }
    });
    return YES;
}

- (void)dealloc {
#if !OS_OBJECT_USE_OBJC
    if (_saveQueue) {
        dispatch_release(_saveQueue);
    }
#endif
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

- (ZCMessage *)upsertMessage:(ZCMessage *)incoming forPeer:(NSString *)peerID sort:(BOOL)sort save:(BOOL)save {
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
        // ack 之前先收到历史拉取或 WebSocket 自消息回显时，把还在 pending 的本地乐观气泡认领合并，
        // 避免同一内容同时存在 local-<seq> 和真实服务器 ID 两条气泡（残留一条最后被判失败）。
        if (!existing) {
            for (ZCMessage *message in list) {
                if (!message.pending || ![message.messageID hasPrefix:@"local-"]) {
                    continue;
                }
                BOOL textMatch = (incoming.text == message.text) || [incoming.text isEqualToString:message.text];
                BOOL typeMatch = (incoming.msgType == message.msgType) || [incoming.msgType isEqualToString:message.msgType];
                BOOL senderMatch = message.fromID.length == 0 || incoming.fromID.length == 0 || [message.fromID isEqualToString:incoming.fromID];
                if (textMatch && typeMatch && senderMatch && message.text.length > 0) {
                    existing = message;
                    break;
                }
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
    if (sort) [self sortMessages:list];
    if (save) [self save];
    return existing;
}

- (ZCMessage *)upsertMessage:(ZCMessage *)incoming forPeer:(NSString *)peerID {
    return [self upsertMessage:incoming forPeer:peerID sort:YES save:YES];
}

- (void)upsertMessages:(NSArray *)messages forPeer:(NSString *)peerID {
    if (messages.count == 0 || peerID.length == 0) return;
    for (ZCMessage *message in messages) {
        [self upsertMessage:message forPeer:peerID sort:NO save:NO];
    }
    NSMutableArray *list = self.messagesByPeer[peerID];
    if (list) [self sortMessages:list];
    [self save];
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

- (void)applyChatDeleteCardID:(long long)cardID state:(NSString *)state forPeer:(NSString *)peerID {
    if (cardID <= 0 || peerID.length == 0) return;
    NSMutableArray *list = self.messagesByPeer[peerID];
    if (!list) return;
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:list.count];
    BOOL changed = NO;
    BOOL done = [state isEqualToString:@"done"];
    for (ZCMessage *message in list) {
        long long mid = [message.messageID longLongValue];
        if (mid == cardID) {
            NSDictionary *card = ZCChatDeleteCardDictionary(message.text);
            NSData *json = ZCJSONSerializeObject(@{
                @"__zchat_del_chat_card": @1,
                @"state": state.length > 0 ? state : @"pending",
                @"from": card[@"from"] ?: @"",
                @"to": card[@"to"] ?: @"",
                @"req_at": card[@"req_at"] ?: @""
            });
            NSString *text = json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
            if (text.length > 0) {
                message.text = text;
                changed = YES;
            }
        }
        if (done && mid != cardID && !(mid > 0 && mid > cardID)) {
            changed = YES;
            continue;
        }
        [kept addObject:message];
    }
    if (changed) {
        self.messagesByPeer[peerID] = kept;
        [self save];
    }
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
