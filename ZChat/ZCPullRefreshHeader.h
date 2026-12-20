#import <UIKit/UIKit.h>

// 经典下拉回弹刷新头（兼容 iOS 5，不依赖 UIRefreshControl）
// 用法：挂到 UITableView 上，在 delegate 的 scrollViewDidScroll / DidEndDragging 里转发，
// 触发 action 后由调用方负责 endRefreshing。
@interface ZCPullRefreshHeader : UIView

@property (nonatomic, copy) void (^action)(void);
@property (nonatomic, copy) NSString *idleTitle;
@property (nonatomic, copy) NSString *readyTitle;
@property (nonatomic, copy) NSString *loadingTitle;
@property (nonatomic, assign, readonly, getter=isRefreshing) BOOL refreshing;

- (instancetype)initWithScrollView:(UIScrollView *)scrollView;

- (void)scrollViewDidScroll:(UIScrollView *)scrollView;
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate;
- (void)endRefreshing;

// 主题切换时调用以刷新颜色
- (void)applyTheme;

@end
