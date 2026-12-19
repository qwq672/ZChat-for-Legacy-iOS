#import "ZCMockService.h"
#import "ZCStore.h"
#import "ZCUtil.h"
#import "ZCSession.h"
#import "ZCBootTrace.h"

@interface ZCMockService ()
@property (nonatomic, copy, readwrite) NSString *currentUserID;
@property (nonatomic, copy, readwrite) NSString *currentUsername;
@property (nonatomic, strong, readwrite) NSArray *contacts;

@property (nonatomic, strong) ZCStore *store;
@property (nonatomic, strong) NSMutableDictionary *contactsByID;
@property (nonatomic, strong) NSMutableDictionary *unreadByPeer;
@property (nonatomic, strong) NSMutableDictionary *serverOnlyMessages;
@property (nonatomic, copy) NSString *activePeerID;
@property (nonatomic, assign) BOOL loggedIn;
@property (nonatomic, assign) NSInteger seqCounter;
@property (nonatomic, assign) BOOL queuedServerMessage;
@end

@implementation ZCMockService

- (instancetype)init {
    self = [super init];
    if (self) {
        _contactsByID = [NSMutableDictionary dictionary];
        _unreadByPeer = [NSMutableDictionary dictionary];
        _serverOnlyMessages = [NSMutableDictionary dictionary];
    }
    return self;
}

- (instancetype)initWithUsername:(NSString *)username userID:(NSString *)userID {
    self = [self init];
    if (self) {
        _currentUsername = [username copy];
        _currentUserID = [userID copy];
    }
    return self;
}

- (BOOL)connected {
    return self.loggedIn;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (ZCContact *)makeContactWithID:(NSString *)userID name:(NSString *)name online:(BOOL)online {
    ZCContact *contact = [[ZCContact alloc] init];
    contact.userID = userID;
    contact.username = name;
    contact.displayName = name;
    contact.online = online;
    if (!online) {
        contact.lastActive = [[NSDate date] dateByAddingTimeInterval:-3600.0 * 5];
    }
    [self.contactsByID setObject:contact forKey:userID];
    return contact;
}

- (void)setupDemoContacts {
    [self.contactsByID removeAllObjects];
    [self makeContactWithID:@"1001" name:@"小助手" online:YES];
    [self makeContactWithID:@"1002" name:@"测试好友" online:YES];
    [self makeContactWithID:@"1003" name:@"阿明" online:NO];
}

- (void)prepareAccount {
    self.store = [[ZCStore alloc] initWithAccountKey:self.currentUserID];
    [self setupDemoContacts];
    [self refreshDerivedState];
    [self scheduleServerOnlyMessage];
}

- (void)scheduleServerOnlyMessage {
    if (self.queuedServerMessage) {
        return;
    }
    self.queuedServerMessage = YES;
    __weak ZCMockService *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ZCMockService *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.loggedIn) {
            return;
        }
        if ([strongSelf.serverOnlyMessages[@"1002"] count] > 0) {
            return;
        }
        ZCBootTrace(@"mock_server_message_timer");
        ZCMessage *message = [[ZCMessage alloc] init];
        message.messageID = [NSString stringWithFormat:@"mock-srv-%lld", (long long)([[NSDate date] timeIntervalSince1970] * 1000)];
        message.fromID = @"1002";
        message.toID = strongSelf.currentUserID;
        message.senderName = @"测试好友";
        message.text = @"这是一条刚刚到达服务器的新消息，点右上角「刷新」就能拉取到～";
        message.msgType = @"text";
        message.createdAt = [NSDate date];
        strongSelf.serverOnlyMessages[@"1002"] = @[message];
    });
}

- (NSString *)previewForLastMessage:(ZCMessage *)message {
    if (!message) {
        return nil;
    }
    NSString *preview = [message previewText];
    if ([message isOutgoingForUser:self.currentUserID]) {
        return [NSString stringWithFormat:@"我: %@", preview];
    }
    return preview;
}

- (void)refreshDerivedState {
    NSMutableArray *sorted = [NSMutableArray array];
    for (ZCContact *contact in [self.contactsByID allValues]) {
        ZCMessage *last = [self.store lastMessageForPeer:contact.userID];
        if (last) {
            contact.lastMessage = [self previewForLastMessage:last];
            contact.lastTime = last.createdAt;
        }
        NSNumber *unread = self.unreadByPeer[contact.userID];
        contact.unreadCount = unread ? [unread integerValue] : 0;
        [sorted addObject:contact];
    }
    [sorted sortUsingComparator:^NSComparisonResult(ZCContact *a, ZCContact *b) {
        NSTimeInterval ta = a.lastTime ? [a.lastTime timeIntervalSince1970] : 0;
        NSTimeInterval tb = b.lastTime ? [b.lastTime timeIntervalSince1970] : 0;
        if (ta > tb) {
            return NSOrderedAscending;
        }
        if (ta < tb) {
            return NSOrderedDescending;
        }
        return [a.displayName compare:b.displayName];
    }];
    self.contacts = [sorted copy];
}

- (void)notifyMessagesChangedForPeer:(NSString *)peerID {
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCServiceMessagesDidChangeNotification
                                                        object:self
                                                      userInfo:@{ZCPeerIDKey: peerID ?: @""}];
}

- (void)notifyContactsChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:ZCServiceContactsDidChangeNotification
                                                        object:self
                                                      userInfo:nil];
}

- (void)loginWithUsername:(NSString *)username
                 password:(NSString *)password
                 remember:(BOOL)remember
               completion:(ZCLoginCompletion)completion {
    NSString *trimmed = [username stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0 || trimmed.length > 20) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"昵称长度需为 1-20 个字符"));
        }
        return;
    }
    self.currentUsername = trimmed;
    self.currentUserID = [@"offline_" stringByAppendingString:ZCStableHashHex(trimmed)];
    self.loggedIn = YES;
    [self prepareAccount];
    if (completion) {
        completion(@{@"uid": self.currentUserID, @"username": self.currentUsername}, nil);
    }
}

- (void)resumeWithCompletion:(ZCLoginCompletion)completion {
    if (self.currentUsername.length == 0 || self.currentUserID.length == 0) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"没有可恢复的离线会话"));
        }
        return;
    }
    self.loggedIn = YES;
    [self prepareAccount];
    if (completion) {
        completion(@{@"uid": self.currentUserID, @"username": self.currentUsername}, nil);
    }
}

- (void)logoutWithCompletion:(ZCErrorCompletion)completion {
    self.loggedIn = NO;
    self.activePeerID = nil;
    self.contacts = @[];
    [self.contactsByID removeAllObjects];
    if (completion) {
        completion(nil);
    }
}

- (void)fetchContactsWithCompletion:(ZCContactsCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    [self refreshDerivedState];
    if (completion) {
        completion([self.contacts copy], nil);
    }
}

- (void)refreshOnlineStatusWithCompletion:(ZCErrorCompletion)completion {
    if (completion) {
        completion(nil);
    }
}

- (NSArray *)messagesForPeer:(NSString *)peerID {
    return [self.store messagesForPeer:peerID];
}

- (void)fetchMessagesWithPeer:(NSString *)peerID
                     beforeID:(NSString *)beforeID
                     markRead:(BOOL)markRead
                   completion:(ZCMessagesCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    ZCContact *contact = self.contactsByID[peerID];
    if (!contact) {
        if (completion) {
            completion(@[], ZCMakeError(ZCChatServiceErrorInvalidInput, @"联系人不存在"));
        }
        return;
    }
    if (beforeID.length == 0) {
        NSArray *queued = self.serverOnlyMessages[peerID];
        if (queued.count > 0) {
            for (ZCMessage *message in queued) {
                [self.store upsertMessage:message forPeer:peerID];
            }
            [self.serverOnlyMessages removeObjectForKey:peerID];
            [self refreshDerivedState];
            [self notifyMessagesChangedForPeer:peerID];
            [self notifyContactsChanged];
        }
    }
    if (markRead) {
        [self markReadWithPeer:peerID];
    }
    if (completion) {
        completion([self.store messagesForPeer:peerID], nil);
    }
}

- (void)scheduleAutoReplyToPeer:(NSString *)peerID text:(NSString *)text {
    if (![peerID isEqualToString:@"1001"] && ![peerID isEqualToString:@"1002"]) {
        return;
    }
    NSString *replyText = nil;
    if ([peerID isEqualToString:@"1001"]) {
        if ([text rangeOfString:@"你好"].location != NSNotFound) {
            replyText = @"你好！我是小助手，离线模式下也会自动回复你～";
        } else if ([text rangeOfString:@"刷新"].location != NSNotFound) {
            replyText = @"刷新按钮会向服务端拉取最新消息，离线模式也会模拟这个动作。";
        } else {
            replyText = [NSString stringWithFormat:@"收到：%@", text];
        }
    } else {
        replyText = [NSString stringWithFormat:@"测试好友自动回复：%@", text];
    }
    __weak ZCMockService *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ZCMockService *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.loggedIn) {
            return;
        }
        if (!strongSelf.contactsByID[peerID]) {
            return;
        }
        ZCMessage *reply = [[ZCMessage alloc] init];
        reply.messageID = [NSString stringWithFormat:@"mock-%lld-%ld", (long long)([[NSDate date] timeIntervalSince1970] * 1000), (long)strongSelf.seqCounter + 1];
        reply.fromID = peerID;
        reply.toID = strongSelf.currentUserID;
        reply.senderName = [strongSelf.contactsByID[peerID] displayName];
        reply.text = replyText;
        reply.msgType = @"text";
        reply.createdAt = [NSDate date];
        [strongSelf.store upsertMessage:reply forPeer:peerID];
        if (![peerID isEqualToString:strongSelf.activePeerID]) {
            NSInteger unread = [strongSelf.unreadByPeer[peerID] integerValue];
            strongSelf.unreadByPeer[peerID] = @(unread + 1);
        }
        [strongSelf refreshDerivedState];
        [strongSelf notifyMessagesChangedForPeer:peerID];
        [strongSelf notifyContactsChanged];
    });
}

- (void)sendText:(NSString *)text toPeer:(NSString *)peerID completion:(ZCSendCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"消息内容不能为空"));
        }
        return;
    }
    ZCContact *contact = self.contactsByID[peerID];
    if (!contact) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"联系人不存在"));
        }
        return;
    }
    self.seqCounter += 1;
    ZCMessage *message = [[ZCMessage alloc] init];
    message.messageID = [NSString stringWithFormat:@"mock-%lld-%ld", (long long)([[NSDate date] timeIntervalSince1970] * 1000), (long)self.seqCounter];
    message.clientSeq = self.seqCounter;
    message.fromID = self.currentUserID;
    message.toID = peerID;
    message.senderName = self.currentUsername;
    message.text = text;
    message.msgType = @"text";
    message.createdAt = [NSDate date];
    [self.store upsertMessage:message forPeer:peerID];
    [self refreshDerivedState];
    [self notifyMessagesChangedForPeer:peerID];
    [self notifyContactsChanged];
    [self scheduleAutoReplyToPeer:peerID text:text];
    if (completion) {
        completion(message, nil);
    }
}

- (void)markReadWithPeer:(NSString *)peerID {
    if (peerID.length == 0) {
        return;
    }
    NSNumber *old = self.unreadByPeer[peerID];
    ZCContact *contact = self.contactsByID[peerID];
    if ((!old || [old integerValue] == 0) && (!contact || contact.unreadCount == 0)) {
        return;
    }
    self.unreadByPeer[peerID] = @0;
    if (contact) {
        contact.unreadCount = 0;
    }
    [self refreshDerivedState];
    [self notifyContactsChanged];
}

- (NSInteger)unreadCountForPeer:(NSString *)peerID {
    return [self.unreadByPeer[peerID] integerValue];
}

- (void)setActivePeerID:(NSString *)peerID {
    _activePeerID = [peerID copy];
}

@end
