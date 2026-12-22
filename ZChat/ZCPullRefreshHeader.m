#import "ZCPullRefreshHeader.h"
#import "ZCUI.h"

static const CGFloat kPullRefreshHeight = 52.0;
static const CGFloat kPullRefreshTrigger = 64.0;

@interface ZCPullRefreshHeader ()
@property (nonatomic, assign) UIScrollView *scrollView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *arrowLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) BOOL ready;
@property (nonatomic, assign, readwrite) BOOL refreshing;
@end

@implementation ZCPullRefreshHeader

- (instancetype)initWithScrollView:(UIScrollView *)scrollView {
    CGFloat width = scrollView.bounds.size.width > 0 ? scrollView.bounds.size.width : 320.0;
    self = [super initWithFrame:CGRectMake(0, -kPullRefreshHeight, width, kPullRefreshHeight)];
    if (self) {
        self.scrollView = scrollView;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        self.backgroundColor = [UIColor clearColor];

        _arrowLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 30.0, 30.0)];
        _arrowLabel.backgroundColor = [UIColor clearColor];
        _arrowLabel.font = [UIFont systemFontOfSize:20.0];
        _arrowLabel.textAlignment = NSTextAlignmentCenter;
        _arrowLabel.text = @"↓";
        [self addSubview:_arrowLabel];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        _spinner.hidesWhenStopped = YES;
        [self addSubview:_spinner];

        _statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _statusLabel.backgroundColor = [UIColor clearColor];
        _statusLabel.font = [UIFont systemFontOfSize:13.0];
        _statusLabel.textAlignment = NSTextAlignmentCenter;
        _statusLabel.text = @"下拉刷新";
        [self addSubview:_statusLabel];

        [self applyTheme];
        [scrollView addSubview:self];
    }
    return self;
}

- (void)applyTheme {
    self.statusLabel.textColor = ZCMutedTextColor();
    self.arrowLabel.textColor = ZCMutedTextColor();
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat centerX = self.bounds.size.width / 2.0;
    self.statusLabel.frame = CGRectMake(0, 15.0, self.bounds.size.width, 22.0);
    self.arrowLabel.center = CGPointMake(centerX - 56.0, kPullRefreshHeight / 2.0);
    self.spinner.center = self.arrowLabel.center;
}

- (void)setArrowUp:(BOOL)up animated:(BOOL)animated {
    void (^apply)(void) = ^{
        self.arrowLabel.transform = up ? CGAffineTransformMakeRotation(M_PI) : CGAffineTransformIdentity;
    };
    if (animated) {
        [UIView animateWithDuration:0.18 animations:apply];
    } else {
        apply();
    }
}

- (void)setStatusText:(NSString *)text {
    if (text.length == 0 || [self.statusLabel.text isEqualToString:text]) {
        return;
    }
    [UIView transitionWithView:self.statusLabel
                      duration:0.14
                       options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                    animations:^{
                        self.statusLabel.text = text;
                    }
                    completion:nil];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (self.refreshing) return;
    CGFloat offset = scrollView.contentOffset.y;
    // 箭头随下拉距离连续旋转（0°→180°），比到达阈值后突然翻转更跟手顺滑
    CGFloat progress = MIN(1.0, MAX(0.0, -offset / kPullRefreshTrigger));
    self.arrowLabel.transform = CGAffineTransformMakeRotation((CGFloat)M_PI * progress);
    self.arrowLabel.alpha = 0.55 + 0.45 * progress;
    if (offset < -kPullRefreshTrigger && scrollView.isDragging) {
        if (!self.ready) {
            self.ready = YES;
            [self setStatusText:self.readyTitle.length > 0 ? self.readyTitle : @"松开刷新"];
        }
    } else {
        if (self.ready) {
            self.ready = NO;
            [self setStatusText:self.idleTitle.length > 0 ? self.idleTitle : @"下拉刷新"];
        }
    }
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (self.refreshing || !self.ready) return;
    if (scrollView.contentOffset.y > -kPullRefreshTrigger) return;
    self.ready = NO;
    self.refreshing = YES;
    self.statusLabel.text = self.loadingTitle.length > 0 ? self.loadingTitle : @"正在刷新…";
    self.arrowLabel.hidden = YES;
    [self.spinner startAnimating];
    [UIView animateWithDuration:0.2 animations:^{
        UIEdgeInsets inset = scrollView.contentInset;
        inset.top = kPullRefreshHeight;
        scrollView.contentInset = inset;
    }];
    if (self.action) {
        self.action();
    }
}

- (void)endRefreshing {
    if (!self.refreshing) return;
    self.refreshing = NO;
    self.statusLabel.text = self.idleTitle.length > 0 ? self.idleTitle : @"下拉刷新";
    self.arrowLabel.hidden = NO;
    self.arrowLabel.alpha = 1.0;
    [self.spinner stopAnimating];
    [self setArrowUp:NO animated:NO];
    UIScrollView *scrollView = self.scrollView;
    [UIView animateWithDuration:0.2 animations:^{
        UIEdgeInsets inset = scrollView.contentInset;
        inset.top = 0;
        scrollView.contentInset = inset;
    }];
}

@end
