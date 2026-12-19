#import <Foundation/Foundation.h>

@interface ZCContact : NSObject

@property (nonatomic, copy) NSString *userID;
@property (nonatomic, copy) NSString *chatType; // @"private" (default) or @"group"
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy) NSString *avatarPath;
@property (nonatomic, assign) BOOL online;
@property (nonatomic, strong) NSDate *lastActive;
@property (nonatomic, copy) NSString *lastMessage;
@property (nonatomic, strong) NSDate *lastTime;
@property (nonatomic, assign) NSInteger unreadCount;

@end
