#import <Foundation/Foundation.h>

@interface ZCMessage : NSObject

@property (nonatomic, copy) NSString *messageID;
@property (nonatomic, assign) NSInteger clientSeq;
@property (nonatomic, copy) NSString *fromID;
@property (nonatomic, copy) NSString *toID;
@property (nonatomic, copy) NSString *senderName;
@property (nonatomic, copy) NSString *senderAvatar;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *msgType;
@property (nonatomic, strong) NSDate *createdAt;
@property (nonatomic, assign) BOOL recalled;
@property (nonatomic, assign) BOOL pending;
@property (nonatomic, assign) BOOL failed;

+ (instancetype)messageWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionaryValue;

- (BOOL)isOutgoingForUser:(NSString *)userID;
- (NSString *)previewText;
- (NSString *)displayText;

@end
