#import <Foundation/Foundation.h>
#import "ZCMessage.h"
#import "ZCContact.h"
#import "ZCJuboPost.h"

extern NSString * const ZCChatServiceErrorDomain;

typedef NS_ENUM(NSInteger, ZCChatServiceErrorCode) {
    ZCChatServiceErrorNetwork = 1,
    ZCChatServiceErrorAuth,
    ZCChatServiceErrorServer,
    ZCChatServiceErrorCert,
    ZCChatServiceErrorProtocol,
    ZCChatServiceErrorInvalidInput
};

extern NSString * const ZCServiceMessagesDidChangeNotification;
extern NSString * const ZCServiceContactsDidChangeNotification;
extern NSString * const ZCServiceConnectionDidChangeNotification;
extern NSString * const ZCServiceSessionDidExpireNotification;
extern NSString * const ZCServiceNoticeNotification;

extern NSString * const ZCMessageKey;
extern NSString * const ZCPeerIDKey;
extern NSString * const ZCErrorMessageKey;

NSError *ZCMakeError(ZCChatServiceErrorCode code, NSString *message);

typedef void (^ZCLoginCompletion)(NSDictionary *userInfo, NSError *error);
typedef void (^ZCContactsCompletion)(NSArray *contacts, NSError *error);
typedef void (^ZCMessagesCompletion)(NSArray *messages, NSError *error);
typedef void (^ZCErrorCompletion)(NSError *error);
typedef void (^ZCSendCompletion)(ZCMessage *message, NSError *error);
typedef void (^ZCAvatarCompletion)(NSString *avatarURL, NSError *error);
typedef void (^ZCUsernameCompletion)(NSString *username, NSError *error);
typedef void (^ZCSearchCompletion)(NSArray *users, NSArray *groups, NSError *error);
typedef void (^ZCRequestsCompletion)(NSArray *friendRequests, NSArray *joinRequests, NSError *error);
typedef void (^ZCGroupMembersCompletion)(NSArray *members, NSError *error);
typedef void (^ZCGroupCompletion)(ZCContact *group, NSError *error);
typedef void (^ZCGroupsCompletion)(NSArray *groups, NSError *error);
typedef void (^ZCJuboCompletion)(NSArray *posts, BOOL hasMore, NSError *error);
typedef void (^ZCJuboDetailCompletion)(ZCJuboPost *post, NSArray *comments, NSError *error);
typedef void (^ZCJuboLikeCompletion)(BOOL liked, NSInteger likes, NSError *error);
typedef void (^ZCJuboCommentCompletion)(NSDictionary *comment, NSError *error);
typedef void (^ZCJuboUploadCompletion)(NSString *imageURL, NSError *error);
typedef void (^ZCCheckinCompletion)(NSInteger gain, NSInteger streak, NSError *error);
typedef void (^ZCPointHistoryCompletion)(NSArray *items, NSError *error);
typedef void (^ZCRedeemCompletion)(NSInteger credit, NSError *error);
typedef void (^ZCMiniAppsCompletion)(NSArray *mine, NSArray *all, NSError *error);
typedef void (^ZCMiniAppsFavsCompletion)(NSArray *mine, NSArray *all, NSArray *favs, NSError *error);
typedef void (^ZCMiniAppFavCompletion)(NSArray *favs, NSError *error);
typedef void (^ZCMiniAppDetailCompletion)(NSDictionary *detail, NSError *error);
typedef void (^ZCAppDogeAppsCompletion)(NSArray *apps, NSError *error);
// 登录设备管理：返回设备字典数组（id、label、ip、last_seen_at、created_at、is_current）
typedef void (^ZCDevicesCompletion)(NSArray *devices, NSError *error);

@protocol ZCChatService <NSObject>

@property (nonatomic, copy, readonly) NSString *currentUserID;
@property (nonatomic, copy, readonly) NSString *currentUsername;
@property (nonatomic, copy, readonly) NSString *currentUserAvatar;
@property (nonatomic, copy, readonly) NSString *currentUserEmail;
@property (nonatomic, assign, readonly) BOOL invisibleEnabled;
@property (nonatomic, strong, readonly) NSDate *invisibleUntil;
@property (nonatomic, assign, readonly) BOOL accountSearchable;
@property (nonatomic, copy, readonly) NSString *officialUserID;
@property (nonatomic, copy, readonly) NSString *officialUsername;
@property (nonatomic, copy, readonly) NSString *officialAvatar;
@property (nonatomic, assign, readonly) BOOL connected;
@property (nonatomic, strong, readonly) NSArray *contacts;

// 站点公告（来自 get_initial_data 的 site.notice，无公告时为 nil）
@property (nonatomic, copy, readonly) NSString *siteNotice;

// Z积分（来自 get_initial_data，签到/兑换后本地同步更新）
@property (nonatomic, assign, readonly) NSInteger zPointsBalance;
@property (nonatomic, assign, readonly) BOOL checkinToday;
@property (nonatomic, assign, readonly) NSInteger checkinStreak;
@property (nonatomic, assign, readonly) NSInteger checkinGain;

- (void)loginWithUsername:(NSString *)username
                 password:(NSString *)password
                 remember:(BOOL)remember
               completion:(ZCLoginCompletion)completion;
- (void)resumeWithCompletion:(ZCLoginCompletion)completion;
- (void)logoutWithCompletion:(ZCErrorCompletion)completion;

// 登录设备管理（对应官方 list_devices / kick_device，仅在线模式有效）
- (void)listDevicesWithCompletion:(ZCDevicesCompletion)completion;
- (void)kickDeviceWithID:(NSString *)deviceID
                 password:(NSString *)password
               completion:(ZCErrorCompletion)completion;

- (void)fetchContactsWithCompletion:(ZCContactsCompletion)completion;
- (void)refreshOnlineStatusWithCompletion:(ZCErrorCompletion)completion;

- (NSArray *)messagesForPeer:(NSString *)peerID;
- (void)fetchMessagesWithPeer:(NSString *)peerID
                     beforeID:(NSString *)beforeID
                     markRead:(BOOL)markRead
                   completion:(ZCMessagesCompletion)completion;
- (void)sendText:(NSString *)text toPeer:(NSString *)peerID completion:(ZCSendCompletion)completion;
- (void)sendImageData:(NSData *)jpegData
            localPath:(NSString *)localPath
               toPeer:(NSString *)peerID
           completion:(ZCSendCompletion)completion;
// 语音使用 AAC/M4A 数据与官方 voice JSON（url、duration），最长 15 秒。
- (void)sendVoiceData:(NSData *)audioData
            localPath:(NSString *)localPath
             duration:(NSInteger)duration
               toPeer:(NSString *)peerID
           completion:(ZCSendCompletion)completion;
// AppDoge 官方软件目录与 __zchat_app_card 文本消息。
- (void)fetchAppDogeAppsWithKeyword:(NSString *)keyword completion:(ZCAppDogeAppsCompletion)completion;
- (void)sendAppDogeApp:(NSDictionary *)app toPeer:(NSString *)peerID completion:(ZCSendCompletion)completion;
- (void)uploadAvatarData:(NSData *)jpegData
               localPath:(NSString *)localPath
              completion:(ZCAvatarCompletion)completion;
- (void)uploadGroupAvatarData:(NSData *)jpegData
                      groupID:(NSString *)groupID
                    localPath:(NSString *)localPath
                   completion:(ZCAvatarCompletion)completion;
- (void)updateUsername:(NSString *)username completion:(ZCUsernameCompletion)completion;
// 开启/延长隐身；hours 为本次时长，关闭时传 0。
- (void)setInvisible:(BOOL)invisible hours:(NSInteger)hours completion:(ZCErrorCompletion)completion;
- (void)setAccountSearchable:(BOOL)searchable completion:(ZCErrorCompletion)completion;
- (void)searchWithKeyword:(NSString *)keyword completion:(ZCSearchCompletion)completion;
- (void)fetchDiscoverGroupsWithCompletion:(ZCGroupsCompletion)completion;
- (void)fetchJuboListBeforeID:(NSString *)beforeID completion:(ZCJuboCompletion)completion;
- (void)postJuboContent:(NSString *)content completion:(ZCErrorCompletion)completion;
- (void)postJuboContent:(NSString *)content images:(NSArray *)images completion:(ZCErrorCompletion)completion;
- (void)fetchJuboDetailWithID:(NSString *)postID completion:(ZCJuboDetailCompletion)completion;
- (void)likeJuboWithID:(NSString *)postID completion:(ZCJuboLikeCompletion)completion;
- (void)commentJuboWithID:(NSString *)postID content:(NSString *)content image:(NSString *)image completion:(ZCJuboCommentCompletion)completion;
- (void)uploadJuboImageData:(NSData *)jpegData completion:(ZCJuboUploadCompletion)completion;
- (void)deleteJuboWithID:(NSString *)postID completion:(ZCErrorCompletion)completion;
- (void)addFriendWithID:(NSString *)userID message:(NSString *)message completion:(ZCErrorCompletion)completion;
- (void)deleteFriendWithID:(NSString *)userID completion:(ZCErrorCompletion)completion;
- (void)setRemark:(NSString *)remark forFriendID:(NSString *)userID completion:(ZCErrorCompletion)completion;
- (void)fetchRequestsWithCompletion:(ZCRequestsCompletion)completion;
- (void)acceptFriendRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion;
- (void)rejectFriendRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion;
- (void)acceptJoinRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion;
- (void)rejectJoinRequestWithID:(NSString *)requestID completion:(ZCErrorCompletion)completion;
- (void)fetchGroupMembersWithGroupID:(NSString *)groupID completion:(ZCGroupMembersCompletion)completion;
- (void)createGroupWithName:(NSString *)name completion:(ZCGroupCompletion)completion;
- (void)joinGroupWithID:(NSString *)groupID message:(NSString *)message completion:(ZCGroupCompletion)completion;
- (void)renameGroupWithID:(NSString *)groupID name:(NSString *)name completion:(ZCErrorCompletion)completion;
- (void)setGroupAnnouncement:(NSString *)announcement groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion;
- (void)removeGroupMember:(NSString *)userID groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion;
- (void)setGroupAdmin:(BOOL)admin forUserID:(NSString *)userID groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion;
- (void)leaveGroupWithID:(NSString *)groupID completion:(ZCErrorCompletion)completion;
- (void)disbandGroupWithID:(NSString *)groupID completion:(ZCErrorCompletion)completion;
- (void)markReadWithPeer:(NSString *)peerID;
- (NSInteger)unreadCountForPeer:(NSString *)peerID;
- (void)setActivePeerID:(NSString *)peerID;
// 撤回消息：自己的消息可撤；群主/管理员可撤群内他人消息（与服务端规则一致）
- (void)recallMessageWithID:(NSString *)messageID peerID:(NSString *)peerID completion:(ZCErrorCompletion)completion;
// 删除本地发送失败的消息（仅允许 failed 状态）
- (BOOL)deleteFailedMessageWithID:(NSString *)messageID peerID:(NSString *)peerID;

// Z积分与签到
- (void)checkinWithCompletion:(ZCCheckinCompletion)completion;
- (void)fetchPointHistoryWithCompletion:(ZCPointHistoryCompletion)completion;
- (void)redeemCode:(NSString *)code completion:(ZCRedeemCompletion)completion;

// 小程序
- (void)fetchMiniAppsWithCompletion:(ZCMiniAppsCompletion)completion;
- (void)fetchMiniAppsWithFavsCompletion:(ZCMiniAppsFavsCompletion)completion;
- (void)setMiniAppFavoriteWithRID:(NSString *)rid fav:(BOOL)fav completion:(ZCMiniAppFavCompletion)completion;
- (void)fetchMiniAppDetailWithRID:(NSString *)rid completion:(ZCMiniAppDetailCompletion)completion;
- (void)touchMiniAppWithRID:(NSString *)rid;
- (void)reportMiniAppWithRID:(NSString *)rid reason:(NSString *)reason completion:(ZCErrorCompletion)completion;
- (void)deleteMiniAppWithID:(NSString *)appID completion:(ZCErrorCompletion)completion;
// 发布/编辑小程序（仅单文件 HTML；kind 为 @"app" 或 @"game"；编辑时 html 传 nil 表示只改信息）
- (void)publishMiniAppWithName:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html completion:(ZCErrorCompletion)completion;
- (void)updateMiniAppWithRID:(NSString *)rid name:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html completion:(ZCErrorCompletion)completion;

@end
