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
extern NSString * const ZCServiceMuteStateDidChangeNotification;
// 特别关心：需要弹出提醒（userInfo: uid, name）或询问是否续费（userInfo: uid, name, cost, balance）
extern NSString * const ZCSpecialCareAlertNotification;
extern NSString * const ZCSpecialCareExtendPromptNotification;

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
typedef void (^ZCInviteAcceptCompletion)(ZCContact *group, BOOL already, NSError *error);
typedef void (^ZCVoiceTranscodeCompletion)(NSString *voiceURL, NSError *error);
typedef void (^ZCMiniAppLogoCompletion)(NSString *logoURL, NSError *error);
typedef void (^ZCMiniAppSharedCompletion)(NSDictionary *data, NSError *error);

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
// 与 WebSocket connected 分开：HTTP 会话是否已完成 online 确认，以及是否有可浏览的离线缓存。
@property (nonatomic, assign, readonly) BOOL sessionOnline;
@property (nonatomic, assign, readonly) BOOL cachedSessionAvailable;
@property (nonatomic, strong, readonly) NSArray *contacts;

// 站点公告（来自 get_initial_data 的 site.notice，无公告时为 nil）
@property (nonatomic, copy, readonly) NSString *siteNotice;
// 新人礼包与发现站点（get_initial_data 的 giftPending/giftClaimed/giftPoints/discoverSites）
@property (nonatomic, assign, readonly) NSInteger giftPending;
@property (nonatomic, assign, readonly) NSInteger giftClaimed;
@property (nonatomic, assign, readonly) NSInteger giftPoints;
@property (nonatomic, strong, readonly) NSArray *discoverSites;

// Z积分（来自 get_initial_data，签到/兑换后本地同步更新）
@property (nonatomic, assign, readonly) NSInteger zPointsBalance;
@property (nonatomic, assign, readonly) BOOL checkinToday;
@property (nonatomic, assign, readonly) NSInteger checkinStreak;
@property (nonatomic, assign, readonly) NSInteger checkinGain;

// 账号禁言状态（来自 get_initial_data 的 muted/muteUntil/muteReason，或服务端拒绝写操作时的 data.muted）
@property (nonatomic, assign, readonly) BOOL accountMuted;
@property (nonatomic, copy, readonly) NSString *muteUntilText;
@property (nonatomic, copy, readonly) NSString *muteReasonText;
// 特别关心剩余推送次数与续费单价（默认 30 Z积分 +10 次，以 actionPrice.care 覆盖）
@property (nonatomic, assign, readonly) NSInteger carePushCount;
@property (nonatomic, assign, readonly) NSInteger careExtendCost;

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

// 群邀请卡片入群（group_invite_accept）
- (void)acceptGroupInviteWithGroupID:(NSString *)groupID completion:(ZCInviteAcceptCompletion)completion;
- (void)toggleGroupAllowAllJoinWithID:(NSString *)groupID completion:(ZCErrorCompletion)completion;
// 会话置顶与免打扰（toggle_pin_chat / toggle_mute_chat）
- (void)togglePinChatWithPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion;
- (void)toggleMuteChatWithPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion;
// 举报消息（report_message）
- (void)reportMessageWithID:(NSString *)messageID chatType:(NSString *)chatType reason:(NSString *)reason completion:(ZCErrorCompletion)completion;
// 网页端 webm/ogg 语音播放失败时的转码兜底（voice_transcode）
- (void)transcodeVoiceWithURL:(NSString *)voiceURL completion:(ZCVoiceTranscodeCompletion)completion;
// 小程序 Logo 上传（multipart miniapp_logo，返回 data.logo）
- (void)uploadMiniAppLogoData:(NSData *)jpegData rid:(NSString *)rid completion:(ZCMiniAppLogoCompletion)completion;
- (void)publishMiniAppWithName:(NSString *)name intro:(NSString *)intro kind:(NSString *)kind html:(NSString *)html logoData:(NSData *)logoData completion:(ZCErrorCompletion)completion;
// 特别关心次数续费（extend_care_pushes，成功后内部更新 carePushCount / zPointsBalance）
- (void)extendCarePushesWithCompletion:(ZCErrorCompletion)completion;
// 小程序云端共享存储（miniapp_shared_get / miniapp_shared），成功返回 data 字典（键值对）
- (void)miniAppSharedGetWithRID:(NSString *)rid completion:(ZCMiniAppSharedCompletion)completion;
- (void)miniAppSharedWithRID:(NSString *)rid op:(NSString *)op key:(NSString *)key value:(NSString *)value setJSON:(NSString *)setJSON removeJSON:(NSString *)removeJSON completion:(ZCMiniAppSharedCompletion)completion;
// 群可被发现与群推荐（set_group_searchable / set_group_recommend / cancel_group_recommend）
- (BOOL)groupSearchableForGroupID:(NSString *)groupID;
- (BOOL)groupRecommendedForGroupID:(NSString *)groupID;
- (void)setGroupSearchable:(BOOL)searchable groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion;
- (void)setGroupRecommendAction:(NSString *)op groupID:(NSString *)groupID completion:(ZCErrorCompletion)completion;
// 新人礼包（claim_newbie_gift / dismiss_newbie_gift）
- (void)claimNewbieGiftWithCompletion:(ZCErrorCompletion)completion;
- (void)dismissNewbieGiftWithCompletion:(ZCErrorCompletion)completion;
// 双方确认删除私聊记录（chat_delete_request / chat_delete_confirm）
- (void)requestChatDeleteWithPeerID:(NSString *)peerID completion:(ZCErrorCompletion)completion;
- (void)respondChatDeleteWithMessageID:(NSString *)messageID accept:(BOOL)accept completion:(ZCErrorCompletion)completion;

@end
