#import <Foundation/Foundation.h>

// 读取软件卡片自带图标；未带图标时从 AppDoge 公开应用列表补齐。
@interface ZCAppDogeIconLoader : NSObject
+ (void)iconURLStringForText:(NSString *)text
                     msgType:(NSString *)msgType
                  completion:(void (^)(NSString *iconURLString))completion;
@end
