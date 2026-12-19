#import <Foundation/Foundation.h>
#import "ZCMessage.h"
#import "ZCContact.h"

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

@protocol ZCChatService <NSObject>

@property (nonatomic, copy, readonly) NSString *currentUserID;
@property (nonatomic, copy, readonly) NSString *currentUsername;
@property (nonatomic, copy, readonly) NSString *currentUserAvatar;
@property (nonatomic, assign, readonly) BOOL connected;
@property (nonatomic, strong, readonly) NSArray *contacts;

- (void)loginWithUsername:(NSString *)username
                 password:(NSString *)password
                 remember:(BOOL)remember
               completion:(ZCLoginCompletion)completion;
- (void)resumeWithCompletion:(ZCLoginCompletion)completion;
- (void)logoutWithCompletion:(ZCErrorCompletion)completion;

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
- (void)uploadAvatarData:(NSData *)jpegData
               localPath:(NSString *)localPath
              completion:(ZCAvatarCompletion)completion;
- (void)uploadGroupAvatarData:(NSData *)jpegData
                      groupID:(NSString *)groupID
                    localPath:(NSString *)localPath
                   completion:(ZCAvatarCompletion)completion;
- (void)updateUsername:(NSString *)username completion:(ZCUsernameCompletion)completion;
- (void)markReadWithPeer:(NSString *)peerID;
- (NSInteger)unreadCountForPeer:(NSString *)peerID;
- (void)setActivePeerID:(NSString *)peerID;

@end
