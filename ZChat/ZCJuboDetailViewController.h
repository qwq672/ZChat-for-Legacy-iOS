#import <UIKit/UIKit.h>

@class ZCJuboPost;

// 巨博详情页：完整正文/图片、点赞、评论列表、文字+图片评论、转发与删除（与官方 2.3.0 对齐）。
@interface ZCJuboDetailViewController : UIViewController

- (instancetype)initWithPostID:(NSString *)postID;
- (instancetype)initWithPost:(ZCJuboPost *)post;

@property (nonatomic, copy) void (^onPostUpdated)(ZCJuboPost *post);
@property (nonatomic, copy) void (^onPostDeleted)(NSString *postID);

@end
