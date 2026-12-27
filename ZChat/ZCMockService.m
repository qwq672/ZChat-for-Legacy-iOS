#import "ZCMockService.h"
#import "ZCStore.h"
#import "ZCUtil.h"
#import "ZCSession.h"
#import "ZCBootTrace.h"
#import "ZCJuboPost.h"
#import "ZCImageLoader.h"
#import <objc/runtime.h>

@interface ZCMockService ()
@property (nonatomic, copy, readwrite) NSString *currentUserID;
@property (nonatomic, copy, readwrite) NSString *currentUsername;
@property (nonatomic, copy, readwrite) NSString *currentUserAvatar;
@property (nonatomic, copy, readwrite) NSString *currentUserEmail;
@property (nonatomic, assign, readwrite) BOOL invisibleEnabled;
@property (nonatomic, strong, readwrite) NSDate *invisibleUntil;
@property (nonatomic, assign, readwrite) BOOL accountSearchable;
@property (nonatomic, copy, readwrite) NSString *officialUserID;
@property (nonatomic, copy, readwrite) NSString *officialUsername;
@property (nonatomic, copy, readwrite) NSString *officialAvatar;
@property (nonatomic, strong, readwrite) NSArray *contacts;
@property (nonatomic, strong) NSMutableDictionary *groupMembersByKey;

@property (nonatomic, strong) ZCStore *store;
@property (nonatomic, strong) NSMutableDictionary *contactsByID;
@property (nonatomic, strong) NSMutableDictionary *unreadByPeer;
@property (nonatomic, strong) NSMutableDictionary *serverOnlyMessages;
@property (nonatomic, copy) NSString *activePeerID;
@property (nonatomic, assign) BOOL loggedIn;
@property (nonatomic, assign) NSInteger seqCounter;
@property (nonatomic, assign) BOOL queuedServerMessage;
@property (nonatomic, strong) NSMutableArray *juboPosts;
@property (nonatomic, assign) BOOL mockCheckinToday;
@property (nonatomic, assign) NSInteger mockCarePushCount;
@property (nonatomic, assign) NSInteger mockCheckinStreak;
@end

static char kZCMockJuboCommentsKey;

@implementation ZCMockService

- (instancetype)init {
    self = [super init];
    if (self) {
        _contactsByID = [NSMutableDictionary dictionary];
        _unreadByPeer = [NSMutableDictionary dictionary];
        _serverOnlyMessages = [NSMutableDictionary dictionary];
        _groupMembersByKey = [NSMutableDictionary dictionary];
        _juboPosts = [NSMutableArray array];
        _currentUserEmail = @"demo@zchat.local";
        _accountSearchable = YES;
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

- (BOOL)sessionOnline {
    return self.loggedIn;
}

- (BOOL)cachedSessionAvailable {
    return NO;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (ZCContact *)makeContactWithID:(NSString *)userID name:(NSString *)name online:(BOOL)online {
    ZCContact *contact = [[ZCContact alloc] init];
    contact.userID = userID;
    contact.chatType = @"private";
    contact.username = name;
    contact.displayName = name;
    contact.isFriend = YES;
    contact.online = online;
    if (!online) {
        contact.lastActive = [[NSDate date] dateByAddingTimeInterval:-3600.0 * 5];
    }
    [self.contactsByID setObject:contact forKey:userID];
    return contact;
}

- (void)setupDemoContacts {
    [self.contactsByID removeAllObjects];
    [self.groupMembersByKey removeAllObjects];
    [self makeContactWithID:@"1001" name:@"小助手" online:YES];
    [self makeContactWithID:@"1002" name:@"测试好友" online:YES];
    [self makeContactWithID:@"1003" name:@"阿明" online:NO];
    ZCContact *zzz = [self makeContactWithID:@"1004" name:@"zzz" online:YES];
    zzz.isFriend = NO;
    NSString *iconPath = [[NSBundle mainBundle] pathForResource:@"Icon-180" ofType:@"png"];
    ZCContact *official = [self makeContactWithID:@"1005" name:@"巨信ZChat" online:YES];
    official.isFriend = YES;
    official.avatarPath = iconPath;
    self.officialUserID = @"1005";
    self.officialUsername = @"巨信ZChat";
    self.officialAvatar = iconPath;

    ZCContact *group = [self makeContactWithID:@"group_2001" name:@"旧设备交流群" online:NO];
    group.chatType = @"group";
    group.isFriend = NO;
    group.isMember = YES;
    group.role = @"owner";
    group.memberCount = 3;
    group.announcement = @"欢迎加入旧设备交流群";
}

- (void)seedDemoImageIfNeeded {
    if ([self.store messagesForPeer:@"1001"].count == 0) {
        NSString *path = [[NSBundle mainBundle] pathForResource:@"Icon-180" ofType:@"png"];
        if (path.length > 0) {
            ZCMessage *message = [[ZCMessage alloc] init];
            message.messageID = @"mock-demo-image-1001";
            message.fromID = @"1001";
            message.toID = self.currentUserID;
            message.senderName = @"小助手";
            message.senderAvatar = [self.contactsByID[@"1001"] avatarPath];
            message.text = path;
            message.msgType = @"image";
            message.createdAt = [[NSDate date] dateByAddingTimeInterval:-120.0];
            [self.store upsertMessage:message forPeer:@"1001"];
        }
    }
    if ([self.store messagesForPeer:@"group_2001"].count == 0) {
        ZCMessage *welcome = [[ZCMessage alloc] init];
        welcome.messageID = @"mock-demo-group-welcome";
        welcome.fromID = @"1002";
        welcome.toID = @"group_2001";
        welcome.senderName = @"测试好友";
        welcome.senderAvatar = [self.contactsByID[@"1002"] avatarPath];
        welcome.text = @"欢迎来到旧设备交流群，这里可以测试群聊和图片发送～";
        welcome.msgType = @"text";
        welcome.createdAt = [[NSDate date] dateByAddingTimeInterval:-60.0];
        [self.store upsertMessage:welcome forPeer:@"group_2001"];
    }
}

- (NSString *)mockUserAvatarDefaultsKey {
    return [NSString stringWithFormat:@"ZChatMockAvatar_%@", self.currentUserID ?: @""];
}

- (NSString *)mockGroupAvatarDefaultsKeyForGroupID:(NSString *)groupID {
    return [NSString stringWithFormat:@"ZChatMockGroupAvatar_%@_%@", self.currentUserID ?: @"", groupID ?: @""];
}

- (void)loadSavedAvatars {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    self.currentUserAvatar = [defaults stringForKey:[self mockUserAvatarDefaultsKey]];
    for (ZCContact *contact in [self.contactsByID allValues]) {
        if ([contact.chatType isEqualToString:@"group"]) {
            NSString *groupID = ZCChatIDFromKey(contact.userID);
            NSString *saved = [defaults stringForKey:[self mockGroupAvatarDefaultsKeyForGroupID:groupID]];
            if (saved.length > 0) {
                contact.avatarPath = saved;
            }
        }
    }
}

- (void)prepareAccount {
    self.store = [[ZCStore alloc] initWithAccountKey:self.currentUserID];
    [self setupDemoContacts];
    [self loadSavedAvatars];
    [self seedDemoImageIfNeeded];
    [self refreshDerivedState];
    [self scheduleServerOnlyMessage];
}

- (void)scheduleServerOnlyMessage {
    if (self.queuedServerMessage) {
        return;
    }
    self.queuedServerMessage = YES;
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ZCMockService *strongSelf = [weakSelf object];
        if (!strongSelf || !strongSelf.loggedIn) {
            return;
        }
        if ([strongSelf.serverOnlyMessages[@"1002"] count] > 0) {
            return;
        }
        ZCEventTrace(@"mock_server_message_timer");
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

- (NSString *)previewForLastMessage:(ZCMessage *)message peerID:(NSString *)peerID {
    if (!message) {
        return nil;
    }
    NSString *preview = [message previewText];
    if ([message isOutgoingForUser:self.currentUserID]) {
        return [NSString stringWithFormat:@"我: %@", preview];
    }
    if (ZCIsGroupChatKey(peerID) && message.senderName.length > 0) {
        return [NSString stringWithFormat:@"%@: %@", message.senderName, preview];
    }
    return preview;
}

- (void)refreshDerivedState {
    NSMutableArray *sorted = [NSMutableArray array];
    for (ZCContact *contact in [self.contactsByID allValues]) {
        ZCMessage *last = [self.store lastMessageForPeer:contact.userID];
        if (last) {
            contact.lastMessage = [self previewForLastMessage:last peerID:contact.userID];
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

#pragma mark - Device management (演示数据)

- (void)listDevicesWithCompletion:(ZCDevicesCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSDate *now = [NSDate date];
    NSArray *devices = @[
        @{@"id": @"1", @"label": @"本机（演示）", @"ip": @"127.0.0.1",
          @"last_seen_at": now, @"created_at": now, @"is_current": @YES},
        @{@"id": @"2", @"label": @"iPhone 4s", @"ip": @"192.168.1.20",
          @"last_seen_at": [now dateByAddingTimeInterval:-3600.0], @"created_at": [now dateByAddingTimeInterval:-86400.0], @"is_current": @NO}
    ];
    if (completion) completion(devices, nil);
}

- (void)kickDeviceWithID:(NSString *)deviceID
                 password:(NSString *)password
               completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    if (deviceID.length == 0 || password.length == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"设备或密码无效"));
        return;
    }
    // 离线演示模式不校验密码，直接提示成功。
    if (completion) completion(nil);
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
            [self.store upsertMessages:queued forPeer:peerID];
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
    BOOL isGroup = ZCIsGroupChatKey(peerID);
    if (!isGroup && ![peerID isEqualToString:@"1001"] && ![peerID isEqualToString:@"1002"]) {
        return;
    }
    NSString *replyText = nil;
    NSString *replyFromID = peerID;
    NSString *replyName = nil;
    if (isGroup) {
        replyFromID = @"1002";
        replyName = @"测试好友";
        if ([text isEqualToString:@"[图片]"]) {
            replyText = @"图片收到啦！";
        } else {
            replyText = [NSString stringWithFormat:@"收到：%@", text];
        }
    } else if ([peerID isEqualToString:@"1001"]) {
        if ([text isEqualToString:@"[图片]"]) {
            replyText = @"图片收到啦，点图片可以看大图～";
        } else if ([text rangeOfString:@"你好"].location != NSNotFound) {
            replyText = @"你好！我是小助手，离线模式下也会自动回复你～";
        } else if ([text rangeOfString:@"刷新"].location != NSNotFound) {
            replyText = @"刷新按钮会向服务端拉取最新消息，离线模式也会模拟这个动作。";
        } else {
            replyText = [NSString stringWithFormat:@"收到：%@", text];
        }
    } else {
        if ([text isEqualToString:@"[图片]"]) {
            replyText = @"测试好友收到图片了～";
        } else {
            replyText = [NSString stringWithFormat:@"测试好友自动回复：%@", text];
        }
    }
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ZCMockService *strongSelf = [weakSelf object];
        if (!strongSelf || !strongSelf.loggedIn) {
            return;
        }
        if (!strongSelf.contactsByID[peerID]) {
            return;
        }
        ZCMessage *reply = [[ZCMessage alloc] init];
        reply.messageID = [NSString stringWithFormat:@"mock-%lld-%ld", (long long)([[NSDate date] timeIntervalSince1970] * 1000), (long)strongSelf.seqCounter + 1];
        reply.fromID = replyFromID;
        reply.toID = isGroup ? peerID : strongSelf.currentUserID;
        reply.senderName = replyName ?: [strongSelf.contactsByID[peerID] displayName];
        reply.senderAvatar = [strongSelf.contactsByID[replyFromID] avatarPath];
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
    message.senderAvatar = self.currentUserAvatar;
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

- (void)sendImageData:(NSData *)jpegData
            localPath:(NSString *)localPath
               toPeer:(NSString *)peerID
           completion:(ZCSendCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    if (jpegData.length == 0 || localPath.length == 0) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"图片数据无效"));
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
    message.senderAvatar = self.currentUserAvatar;
    message.text = localPath;
    message.msgType = @"image";
    message.createdAt = [NSDate date];
    [self.store upsertMessage:message forPeer:peerID];
    [self refreshDerivedState];
    [self notifyMessagesChangedForPeer:peerID];
    [self notifyContactsChanged];
    [self scheduleAutoReplyToPeer:peerID text:@"[图片]"];
    if (completion) {
        completion(message, nil);
    }
}

- (void)sendVoiceData:(NSData *)audioData
            localPath:(NSString *)localPath
             duration:(NSInteger)duration
               toPeer:(NSString *)peerID
           completion:(ZCSendCompletion)completion {
    if (!self.loggedIn || audioData.length == 0 || !self.contactsByID[peerID]) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"语音或联系人无效"));
        return;
    }
    self.seqCounter += 1;
    ZCMessage *message = [[ZCMessage alloc] init];
    message.messageID = [NSString stringWithFormat:@"mock-voice-%ld", (long)self.seqCounter];
    message.clientSeq = self.seqCounter;
    message.fromID = self.currentUserID;
    message.toID = peerID;
    message.senderName = self.currentUsername;
    message.senderAvatar = self.currentUserAvatar;
    message.text = localPath;
    message.msgType = @"voice";
    message.createdAt = [NSDate date];
    [self.store upsertMessage:message forPeer:peerID];
    [self refreshDerivedState];
    [self notifyMessagesChangedForPeer:peerID];
    [self notifyContactsChanged];
    if (completion) completion(message, nil);
}

- (void)fetchAppDogeAppsWithKeyword:(NSString *)keyword completion:(ZCAppDogeAppsCompletion)completion {
    NSArray *apps = @[@{@"id": @1, @"name": @"AppDoge 示例", @"version": @"1.0",
                        @"size_text": @"1 MB", @"download_page": @"https://appdoge.cn/app/1"}];
    if (completion) completion(apps, nil);
}

- (void)sendAppDogeApp:(NSDictionary *)app toPeer:(NSString *)peerID completion:(ZCSendCompletion)completion {
    NSMutableDictionary *card = [app mutableCopy];
    card[@"__zchat_app_card"] = @1;
    NSData *data = ZCJSONSerializeObject(card);
    NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"";
    [self sendText:text toPeer:peerID completion:completion];
}

- (void)uploadAvatarData:(NSData *)jpegData
               localPath:(NSString *)localPath
              completion:(ZCAvatarCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    if (jpegData.length == 0 || localPath.length == 0) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"头像数据无效"));
        }
        return;
    }
    self.currentUserAvatar = localPath;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:localPath forKey:[self mockUserAvatarDefaultsKey]];
    [defaults synchronize];
    [self notifyContactsChanged];
    [self notifyMessagesChangedForPeer:nil];
    if (completion) {
        completion(localPath, nil);
    }
}

- (void)uploadGroupAvatarData:(NSData *)jpegData
                      groupID:(NSString *)groupID
                    localPath:(NSString *)localPath
                   completion:(ZCAvatarCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    if (jpegData.length == 0 || localPath.length == 0 || groupID.length == 0) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"头像数据无效"));
        }
        return;
    }
    NSString *key = ZCGroupChatKey(groupID);
    ZCContact *contact = self.contactsByID[key];
    if (!contact) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"群聊不存在"));
        }
        return;
    }
    contact.avatarPath = localPath;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:localPath forKey:[self mockGroupAvatarDefaultsKeyForGroupID:groupID]];
    [defaults synchronize];
    [self notifyContactsChanged];
    [self notifyMessagesChangedForPeer:key];
    if (completion) {
        completion(localPath, nil);
    }
}

- (NSArray *)mockMembersForGroupKey:(NSString *)groupKey {
    NSArray *existing = self.groupMembersByKey[groupKey];
    if (existing) {
        return existing;
    }
    NSMutableArray *members = [NSMutableArray array];
    ZCContact *me = [[ZCContact alloc] init];
    me.userID = self.currentUserID;
    me.chatType = @"private";
    me.username = self.currentUsername;
    me.displayName = self.currentUsername;
    me.avatarPath = self.currentUserAvatar;
    me.role = @"owner";
    me.isFriend = YES;
    [members addObject:me];
    NSArray *memberIDs = @[@"1001", @"1002", @"1003"];
    for (NSString *memberID in memberIDs) {
        ZCContact *source = self.contactsByID[memberID];
        if (!source) continue;
        ZCContact *member = [[ZCContact alloc] init];
        member.userID = memberID;
        member.chatType = @"private";
        member.username = source.username;
        member.displayName = source.displayName;
        member.avatarPath = source.avatarPath;
        member.isFriend = source.isFriend;
        member.role = [memberID isEqualToString:@"1002"] ? @"admin" : @"member";
        [members addObject:member];
    }
    self.groupMembersByKey[groupKey] = [members copy];
    return [members copy];
}

- (void)searchWithKeyword:(NSString *)keyword completion:(ZCSearchCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *needle = [[keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if (needle.length == 0) {
        if (completion) completion(@[], @[], nil);
        return;
    }
    NSMutableArray *users = [NSMutableArray array];
    NSMutableArray *groups = [NSMutableArray array];
    for (ZCContact *contact in [self.contactsByID allValues]) {
        if ([contact.chatType isEqualToString:@"group"]) {
            if ([[contact.username lowercaseString] rangeOfString:needle].location != NSNotFound) {
                [groups addObject:contact];
            }
        } else {
            if ([contact.userID isEqualToString:self.currentUserID]) continue;
            NSString *haystack = [NSString stringWithFormat:@"%@ %@ %@", contact.username ?: @"", contact.displayName ?: @"", contact.remark ?: @""];
            if ([[haystack lowercaseString] rangeOfString:needle].location != NSNotFound) {
                [users addObject:contact];
            }
        }
    }
    if (completion) completion([users copy], [groups copy], nil);
}

- (void)fetchDiscoverGroupsWithCompletion:(ZCGroupsCompletion)completion {
    NSMutableArray *groups = [NSMutableArray array];
    for (ZCContact *contact in [self.contactsByID allValues]) {
        if ([contact.chatType isEqualToString:@"group"] && !contact.isMember) {
            [groups addObject:contact];
        }
    }
    if (completion) completion([groups copy], nil);
}

#pragma mark - Jubo

- (void)seedDemoJuboIfNeeded {
    if (self.juboPosts.count > 0) {
        return;
    }
    NSString *iconPath = [[NSBundle mainBundle] pathForResource:@"Icon-180" ofType:@"png"];
    NSArray *samples = @[
        @{@"name": @"巨信ZChat", @"avatar": iconPath ?: @"", @"content": @"欢迎使用巨博！这里可以发布动态、分享图片，旧设备也能流畅浏览～",
          @"age": @(120.0), @"mine": @NO, @"images": @[]},
        @{@"name": @"小助手", @"avatar": @"", @"content": @"离线演示模式：发布、删除都在本地进行，刷新页面后仍可查看。切换到在线模式即可同步服务器数据。",
          @"age": @(3600.0), @"mine": @NO, @"images": @[]},
        @{@"name": self.currentUsername ?: @"我", @"avatar": self.currentUserAvatar ?: @"", @"content": @"这是我的第一条巨博动态 ✌️",
          @"age": @(86400.0), @"mine": @YES, @"images": @[]}
    ];
    for (NSDictionary *sample in samples) {
        ZCJuboPost *post = [[ZCJuboPost alloc] init];
        post.postID = [NSString stringWithFormat:@"mock-jubo-%lld", (long long)([[NSDate date] timeIntervalSince1970] * 1000) + (long long)self.juboPosts.count];
        post.name = ZCStringValue(sample[@"name"]);
        post.avatar = ZCStringValue(sample[@"avatar"]);
        post.content = ZCStringValue(sample[@"content"]);
        post.images = sample[@"images"];
        post.mine = [sample[@"mine"] boolValue];
        post.createdAt = [NSDate dateWithTimeIntervalSince1970:[[NSDate date] timeIntervalSince1970] - [sample[@"age"] doubleValue]];
        [self.juboPosts addObject:post];
    }
    [self.juboPosts sortUsingComparator:^NSComparisonResult(ZCJuboPost *a, ZCJuboPost *b) {
        return [b.createdAt compare:a.createdAt];
    }];
}

- (void)fetchJuboListBeforeID:(NSString *)beforeID completion:(ZCJuboCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, NO, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    [self seedDemoJuboIfNeeded];
    NSMutableArray *posts = [NSMutableArray array];
    for (ZCJuboPost *post in self.juboPosts) {
        if (beforeID.length > 0 && [post.postID compare:beforeID] != NSOrderedDescending) {
            continue;
        }
        [posts addObject:post];
    }
    if (completion) completion([posts copy], NO, nil);
}

- (NSMutableDictionary *)mockJuboCommentsByID {
    NSMutableDictionary *dict = objc_getAssociatedObject(self, &kZCMockJuboCommentsKey);
    if (!dict) {
        dict = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(self, &kZCMockJuboCommentsKey, dict, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return dict;
}

- (ZCJuboPost *)mockJuboPostForID:(NSString *)postID {
    for (ZCJuboPost *post in self.juboPosts) {
        if ([post.postID isEqualToString:postID]) return post;
    }
    return nil;
}

- (void)postJuboContent:(NSString *)content completion:(ZCErrorCompletion)completion {
    [self postJuboContent:content images:nil completion:completion];
}

- (void)postJuboContent:(NSString *)content images:(NSArray *)images completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *text = [content stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray *validImages = [NSMutableArray array];
    for (id item in images) {
        NSString *url = ZCStringValue(item);
        if (url.length > 0) [validImages addObject:url];
    }
    if (text.length == 0 && validImages.count == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"写点什么，或者加张图片"));
        return;
    }
    [self seedDemoJuboIfNeeded];
    ZCJuboPost *post = [[ZCJuboPost alloc] init];
    post.postID = [NSString stringWithFormat:@"mock-jubo-%lld", (long long)([[NSDate date] timeIntervalSince1970] * 1000)];
    post.name = self.currentUsername ?: @"我";
    post.avatar = self.currentUserAvatar ?: @"";
    post.content = text;
    post.images = [validImages copy];
    post.mine = YES;
    post.createdAt = [NSDate date];
    [self.juboPosts insertObject:post atIndex:0];
    if (completion) completion(nil);
}

- (void)fetchJuboDetailWithID:(NSString *)postID completion:(ZCJuboDetailCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    ZCJuboPost *post = [self mockJuboPostForID:postID];
    if (!post) {
        if (completion) completion(nil, nil, ZCMakeError(ZCChatServiceErrorServer, @"这条巨博不存在或已删除"));
        return;
    }
    NSArray *comments = [self mockJuboCommentsByID][post.postID] ?: @[];
    if (completion) completion(post, comments, nil);
}

- (void)likeJuboWithID:(NSString *)postID completion:(ZCJuboLikeCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(NO, 0, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    ZCJuboPost *post = [self mockJuboPostForID:postID];
    if (!post) {
        if (completion) completion(NO, 0, ZCMakeError(ZCChatServiceErrorServer, @"动态不存在"));
        return;
    }
    post.liked = !post.liked;
    post.likes = MAX(0, post.likes + (post.liked ? 1 : -1));
    if (completion) completion(post.liked, post.likes, nil);
}

- (void)commentJuboWithID:(NSString *)postID content:(NSString *)content image:(NSString *)image completion:(ZCJuboCommentCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    ZCJuboPost *post = [self mockJuboPostForID:postID];
    if (!post) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorServer, @"动态不存在"));
        return;
    }
    NSString *text = [ZCStringValue(content) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSDictionary *comment = @{@"name": self.currentUsername ?: @"我", @"avatar": self.currentUserAvatar ?: @"",
                              @"content": text, @"image": image ?: @"",
                              @"created_at": @((NSInteger)[[NSDate date] timeIntervalSince1970])};
    NSMutableDictionary *store = [self mockJuboCommentsByID];
    NSMutableArray *list = [store[post.postID] mutableCopy] ?: [NSMutableArray array];
    [list addObject:comment];
    store[post.postID] = list;
    post.commentsCount = list.count;
    if (completion) completion(comment, nil);
}

- (void)uploadJuboImageData:(NSData *)jpegData completion:(ZCJuboUploadCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *localPath = [ZCImageLoader saveUploadImageData:jpegData];
    if (completion) completion(localPath, nil);
}

- (void)deleteJuboWithID:(NSString *)postID completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    NSString *identifier = ZCStringValue(postID);
    ZCJuboPost *target = nil;
    for (ZCJuboPost *post in self.juboPosts) {
        if ([post.postID isEqualToString:identifier]) {
            target = post;
            break;
        }
    }
    if (!target) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"动态不存在"));
        return;
    }
    [self.juboPosts removeObjectIdenticalTo:target];
    if (completion) completion(nil);
}

- (void)addFriendWithID:(NSString *)userID message:(NSString *)message completion:(ZCErrorCompletion)completion {
    if (!self.loggedIn) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        return;
    }
    ZCContact *contact = self.contactsByID[userID];
    if (!contact) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"用户不存在"));
        return;
    }
    if ([contact.chatType isEqualToString:@"group"]) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"无法添加群聊为好友"));
        return;
    }
    if (contact.isFriend) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"你们已经是好友"));
        return;
    }
    contact.isFriend = YES;
    [self notifyContactsChanged];
    if (completion) completion(nil);
}

- (void)deleteFriendWithID:(NSString *)userID completion:(ZCErrorCompletion)completion {
    ZCContact *contact = self.contactsByID[userID];
    if (!contact || [contact.chatType isEqualToString:@"group"]) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"好友不存在"));
        return;
    }
    [self.contactsByID removeObjectForKey:userID];
    if ([self.activePeerID isEqualToString:userID]) self.activePeerID = nil;
    [self refreshDerivedState];
    [self notifyContactsChanged];
    if (completion) completion(nil);
}

- (void)setRemark:(NSString *)remark forFriendID:(NSString *)userID completion:(ZCErrorCompletion)completion {
    ZCContact *contact = self.contactsByID[userID];
    if (!contact || [contact.chatType isEqualToString:@"group"]) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"好友不存在"));
        return;
    }
    NSString *trimmed = [remark stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    contact.remark = trimmed;
    contact.displayName = trimmed.length > 0 ? trimmed : contact.username;
    [self refreshDerivedState];
    [self notifyContactsChanged];
    if (completion) completion(nil);
}

- (void)fetchRequestsWithCompletion:(ZCRequestsCompletion)completion {
    if (completion) completion(@[], @[], nil);
}

- (void)acceptFriendRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion {
    if (completion) completion(nil);
}

- (void)rejectFriendRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion {
    if (completion) completion(nil);
}

- (void)acceptJoinRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion {
    if (completion) completion(nil);
}

- (void)rejectJoinRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion {
    if (completion) completion(nil);
}

- (void)fetchGroupMembersWithGroupID:(NSString *)groupID completion:(ZCGroupMembersCompletion)completion {
    NSString *key = ZCGroupChatKey(groupID);
    if (!self.contactsByID[key]) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"群聊不存在"));
        return;
    }
    NSArray *members = [self mockMembersForGroupKey:key];
    ZCContact *group = self.contactsByID[key];
    group.memberCount = members.count;
    if (completion) completion(members, nil);
}

- (void)createGroupWithName:(NSString *)name completion:(ZCGroupCompletion)completion {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"请输入群名称"));
        return;
    }
    NSString *groupID = [NSString stringWithFormat:@"%lld", (long long)([[NSDate date] timeIntervalSince1970] * 1000.0)];
    NSString *key = ZCGroupChatKey(groupID);
    ZCContact *group = [[ZCContact alloc] init];
    group.userID = key;
    group.chatType = @"group";
    group.username = trimmed;
    group.displayName = trimmed;
    group.isMember = YES;
    group.isFriend = NO;
    group.role = @"owner";
    group.memberCount = 1;
    group.announcement = @"";
    self.contactsByID[key] = group;
    [self refreshDerivedState];
    [self notifyContactsChanged];
    if (completion) completion(group, nil);
}

- (void)joinGroupWithID:(NSString *)groupID message:(NSString *)message completion:(ZCGroupCompletion)completion {
    NSString *key = ZCGroupChatKey(groupID);
    ZCContact *group = self.contactsByID[key];
    if (!group) {
        group = [[ZCContact alloc] init];
        group.userID = key;
        group.chatType = @"group";
        group.username = [NSString stringWithFormat:@"群聊 %@", groupID];
        group.displayName = group.username;
        group.isFriend = NO;
        self.contactsByID[key] = group;
    }
    group.isMember = YES;
    if (group.role.length == 0) group.role = @"member";
    [self refreshDerivedState];
    [self notifyContactsChanged];
    if (completion) completion(group, nil);
}

- (void)renameGroupWithID:(NSString *)groupID name:(NSString *)name completion:(ZCErrorCompletion)completion {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"请输入群名称"));
        return;
    }
    ZCContact *group = self.contactsByID[ZCGroupChatKey(groupID)];
    if (!group) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"群聊不存在"));
        return;
    }
    group.username = trimmed;
    group.displayName = trimmed;
    [self refreshDerivedState];
    [self notifyContactsChanged];
    if (completion) completion(nil);
}

- (void)setGroupAnnouncement:(NSString *)announcement groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    ZCContact *group = self.contactsByID[ZCGroupChatKey(groupID)];
    if (!group) {
        if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"群聊不存在"));
        return;
    }
    group.announcement = [announcement stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [self notifyContactsChanged];
    if (completion) completion(nil);
}

- (void)removeGroupMember:(NSString *)userID groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    NSString *key = ZCGroupChatKey(groupID);
    NSArray *members = [self mockMembersForGroupKey:key];
    NSMutableArray *updated = [NSMutableArray array];
    for (ZCContact *member in members) {
        if (![member.userID isEqualToString:userID]) {
            [updated addObject:member];
        }
    }
    self.groupMembersByKey[key] = [updated copy];
    ZCContact *group = self.contactsByID[key];
    if (group) group.memberCount = updated.count;
    [self notifyContactsChanged];
    if (completion) completion(nil);
}

- (void)setGroupAdmin:(BOOL)admin forUserID:(NSString *)userID groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    NSString *key = ZCGroupChatKey(groupID);
    NSArray *members = [self mockMembersForGroupKey:key];
    NSMutableArray *updated = [NSMutableArray array];
    for (ZCContact *member in members) {
        if ([member.userID isEqualToString:userID]) {
            ZCContact *copy = [[ZCContact alloc] init];
            copy.userID = member.userID;
            copy.chatType = member.chatType;
            copy.username = member.username;
            copy.displayName = member.displayName;
            copy.avatarPath = member.avatarPath;
            copy.isFriend = member.isFriend;
            copy.role = admin ? @"admin" : @"member";
            [updated addObject:copy];
        } else {
            [updated addObject:member];
        }
    }
    self.groupMembersByKey[key] = [updated copy];
    if (completion) completion(nil);
}

- (void)leaveGroupWithID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    NSString *key = ZCGroupChatKey(groupID);
    [self.contactsByID removeObjectForKey:key];
    [self.groupMembersByKey removeObjectForKey:key];
    if ([self.activePeerID isEqualToString:key]) self.activePeerID = nil;
    [self refreshDerivedState];
    [self notifyContactsChanged];
    if (completion) completion(nil);
}

- (void)disbandGroupWithID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    [self leaveGroupWithID:groupID completion:completion];
}

- (void)updateUsername:(NSString *)username completion:(ZCUsernameCompletion)completion {
    if (!self.loggedIn) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorAuth, @"未登录"));
        }
        return;
    }
    NSString *trimmed = [username stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0 || trimmed.length > 20) {
        if (completion) {
            completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"昵称长度需为 1-20 个字符"));
        }
        return;
    }
    self.currentUsername = trimmed;
    [[ZCSession sharedSession] updateOfflineUsername:trimmed];
    [self notifyContactsChanged];
    [self notifyMessagesChangedForPeer:nil];
    if (completion) {
        completion(trimmed, nil);
    }
}

- (void)setInvisible:(BOOL)invisible hours:(NSInteger)hours completion:(ZCErrorCompletion)completion {
    self.invisibleEnabled = invisible;
    self.invisibleUntil = invisible ? [NSDate dateWithTimeIntervalSinceNow:MAX(1, hours) * 3600.0] : nil;
    if (completion) completion(nil);
}

- (void)setAccountSearchable:(BOOL)searchable completion:(ZCErrorCompletion)completion {
    self.accountSearchable = searchable;
    if (completion) completion(nil);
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

- (BOOL)deleteFailedMessageWithID:(NSString *)messageID peerID:(NSString *)peerID {
    if (![self.store deleteFailedMessageWithID:messageID forPeer:peerID]) {
        return NO;
    }
    ZCContact *contact = self.contactsByID[peerID];
    if (contact) {
        ZCMessage *last = [self.store lastMessageForPeer:peerID];
        contact.lastMessage = last ? [self previewForLastMessage:last peerID:peerID] : nil;
        contact.lastTime = last.createdAt;
    }
    [self refreshDerivedState];
    [self notifyContactsChanged];
    [self notifyMessagesChangedForPeer:peerID];
    return YES;
}

- (void)recallMessageWithID:(NSString *)messageID peerID:(NSString *)peerID completion:(ZCErrorCompletion)completion {
    // 本地演示模式：直接在本地标记撤回
    [self.store markMessageRecalledWithID:messageID];
    [self notifyMessagesChangedForPeer:peerID];
    if (completion) completion(nil);
}

#pragma mark - Z积分与签到（演示数据）

- (NSInteger)zPointsBalance { return 120; }
- (BOOL)checkinToday { return _mockCheckinToday; }
- (NSInteger)checkinStreak { return _mockCheckinStreak; }
- (NSInteger)checkinGain { return 5; }

- (void)checkinWithCompletion:(ZCCheckinCompletion)completion {
    if (_mockCheckinToday) {
        if (completion) completion(0, _mockCheckinStreak, ZCMakeError(ZCChatServiceErrorInvalidInput, @"今天已经签到过了"));
        return;
    }
    _mockCheckinToday = YES;
    _mockCheckinStreak += 1;
    if (completion) completion(5, _mockCheckinStreak, nil);
}

- (void)fetchPointHistoryWithCompletion:(ZCPointHistoryCompletion)completion {
    NSArray *items = @[
        @{@"reason": @"每日签到", @"delta": @5},
        @{@"reason": @"新人礼包", @"delta": @50}
    ];
    if (completion) completion(items, nil);
}

- (void)redeemCode:(NSString *)code completion:(ZCRedeemCompletion)completion {
    if (completion) completion(0, ZCMakeError(ZCChatServiceErrorInvalidInput, @"演示模式不支持兑换"));
}

#pragma mark - 小程序（演示数据为空）

- (void)fetchMiniAppsWithCompletion:(ZCMiniAppsCompletion)completion {
    if (completion) completion(@[], @[], nil);
}

- (void)fetchMiniAppsWithFavsCompletion:(ZCMiniAppsFavsCompletion)completion {
    if (completion) completion(@[], @[], @[], nil);
}

- (void)setMiniAppFavoriteWithRID:(NSString *)rid fav:(BOOL)fav completion:(ZCMiniAppFavCompletion)completion {
    if (completion) completion(@[], nil);
}

- (void)fetchMiniAppDetailWithRID:(NSString *)rid completion:(ZCMiniAppDetailCompletion)completion {
    if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"小程序不存在"));
}

- (void)touchMiniAppWithRID:(NSString *)rid {
}

- (void)reportMiniAppWithRID:(NSString *)rid reason:(NSString *)reason completion:(ZCErrorCompletion)completion {
    if (completion) completion(nil);
}

- (void)deleteMiniAppWithID:(NSString *)appID completion:(ZCErrorCompletion)completion {
    if (completion) completion(nil);
}

- (void)publishMiniAppWithName:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html completion:(ZCErrorCompletion)completion {
    if (completion) completion(nil);
}

- (void)updateMiniAppWithRID:(NSString *)rid name:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html completion:(ZCErrorCompletion)completion {
    if (completion) completion(nil);
}

- (NSString *)siteNotice {
    return nil; // 演示模式无公告
}


#pragma mark - 官方同步补充功能（演示桩）

- (BOOL)accountMuted { return NO; }
- (NSString *)muteUntilText { return nil; }
- (NSString *)muteReasonText { return nil; }
- (NSInteger)carePushCount { return _mockCarePushCount > 0 ? _mockCarePushCount : 10; }
- (NSInteger)careExtendCost { return 30; }

- (void)acceptGroupInviteWithGroupID:(NSString *)groupID completion:(ZCInviteAcceptCompletion)completion {
    if (completion) completion(nil, NO, ZCMakeError(ZCChatServiceErrorInvalidInput, @"离线演示模式不支持群邀请"));
}

- (void)toggleGroupAllowAllJoinWithID:(NSString *)groupID completion:(ZCErrorCompletion)completion {
    if (completion) completion(ZCMakeError(ZCChatServiceErrorInvalidInput, @"离线演示模式不支持此操作"));
}

- (void)togglePinChatWithPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion {
    [self mockToggleContactFlag:@"pinned" forPeerID:peerID];
    if (completion) completion(nil);
}

- (void)toggleMuteChatWithPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion {
    [self mockToggleContactFlag:@"muted" forPeerID:peerID];
    if (completion) completion(nil);
}

- (void)mockToggleContactFlag:(NSString *)flag forPeerID:(NSString *)peerID {
    for (ZCContact *contact in self.contacts) {
        if ([contact.userID isEqualToString:peerID]) {
            if ([flag isEqualToString:@"pinned"]) contact.pinned = !contact.pinned;
            else contact.muted = !contact.muted;
            break;
        }
    }
    self.contacts = [[self.contacts sortedArrayUsingComparator:^NSComparisonResult(ZCContact *a, ZCContact *b) {
        if (a.pinned != b.pinned) return a.pinned ? NSOrderedAscending : NSOrderedDescending;
        return 0;
    }] copy];
    [self notifyContactsChanged];
}

- (void)reportMessageWithID:(NSString *)messageID chatType:(NSString *)chatType reason:(NSString *)reason completion:(ZCErrorCompletion)completion {
    if (completion) completion(nil);
}

- (void)transcodeVoiceWithURL:(NSString *)voiceURL completion:(ZCVoiceTranscodeCompletion)completion {
    if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"离线演示模式不支持语音转码"));
}

- (void)uploadMiniAppLogoData:(NSData *)jpegData rid:(NSString *)rid completion:(ZCMiniAppLogoCompletion)completion {
    if (completion) completion(nil, ZCMakeError(ZCChatServiceErrorInvalidInput, @"离线演示模式不支持上传 Logo"));
}

- (void)publishMiniAppWithName:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html logoData:(NSData *)logoData completion:(ZCErrorCompletion)completion {
    [self publishMiniAppWithName:name intro:intro kind:kind html:html completion:completion];
}

- (void)extendCarePushesWithCompletion:(ZCErrorCompletion)completion {
    _mockCarePushCount = [self carePushCount] + 10;
    if (completion) completion(nil);
}

- (void)miniAppSharedGetWithRID:(NSString *)rid completion:(ZCMiniAppSharedCompletion)completion {
    if (completion) completion(@{}, nil);
}

- (void)miniAppSharedWithRID:(NSString *)rid op:(NSString *)op key:(NSString *)key value:(NSString *)value setJSON:(NSString *)setJSON removeJSON:(NSString *)removeJSON completion:(ZCMiniAppSharedCompletion)completion {
    if (completion) completion(@{}, nil);
}

- (NSInteger)giftPending { return 0; }
- (NSInteger)giftClaimed { return 1; }
- (NSInteger)giftPoints { return 50; }
- (NSArray *)discoverSites { return @[]; }
- (BOOL)groupSearchableForGroupID:(NSString *)groupID { return YES; }
- (BOOL)groupRecommendedForGroupID:(NSString *)groupID { return NO; }
- (void)setGroupSearchable:(BOOL)searchable groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion { if (completion) completion(nil); }
- (void)setGroupRecommendAction:(NSString *)op groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion { if (completion) completion(nil); }
- (void)claimNewbieGiftWithCompletion:(ZCErrorCompletion)completion { if (completion) completion(nil); }
- (void)dismissNewbieGiftWithCompletion:(ZCErrorCompletion)completion { if (completion) completion(nil); }
- (void)requestChatDeleteWithPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion { if (completion) completion(nil); }
- (void)respondChatDeleteWithMessageID:(NSString *)messageID accept:(BOOL)accept completion:(ZCErrorCompletion)completion { if (completion) completion(nil); }
@end
