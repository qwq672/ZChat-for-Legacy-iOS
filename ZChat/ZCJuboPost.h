#import <Foundation/Foundation.h>

// 巨博（Jubo）动态模型。字段与官方前端 jubo_list 返回的 item 对应：
// id / name / avatar / content / images / created_at / mine / liked / likes / comments(数量)
@interface ZCJuboPost : NSObject

@property (nonatomic, copy) NSString *postID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *avatar;
@property (nonatomic, copy) NSString *content;
@property (nonatomic, strong) NSArray *images;
@property (nonatomic, strong) NSDate *createdAt;
@property (nonatomic, assign) BOOL mine;
@property (nonatomic, assign) BOOL liked;
@property (nonatomic, assign) NSInteger likes;
@property (nonatomic, assign) NSInteger commentsCount;

+ (instancetype)postWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionaryValue;

@end
