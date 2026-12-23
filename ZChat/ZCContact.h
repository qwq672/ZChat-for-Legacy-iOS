#import <Foundation/Foundation.h>

@interface ZCContact : NSObject

@property (nonatomic, copy) NSString *userID;
@property (nonatomic, copy) NSString *chatType; // @"private" (default) or @"group"
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy) NSString *avatarPath;
@property (nonatomic, copy) NSString *remark;
@property (nonatomic, assign) BOOL isFriend;
@property (nonatomic, assign) BOOL isMember;
@property (nonatomic, copy) NSString *role;
@property (nonatomic, assign) NSInteger memberCount;
@property (nonatomic, copy) NSString *announcement;
@property (nonatomic, assign) BOOL online;
@property (nonatomic, strong) NSDate *lastActive;
@property (nonatomic, copy) NSString *lastMessage;
@property (nonatomic, strong) NSDate *lastTime;
@property (nonatomic, assign) NSInteger unreadCount;
@property (nonatomic, assign) BOOL pinned;
@property (nonatomic, copy) NSString *pinnedAt;
@property (nonatomic, assign) BOOL muted;
@property (nonatomic, assign) BOOL banned;
@property (nonatomic, assign) BOOL allowAllJoin;

@end
