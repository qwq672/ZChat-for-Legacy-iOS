#import "ZCJuboViewController.h"
#import "ZCJuboPost.h"
#import "ZCJuboComposeViewController.h"
#import "ZCJuboDetailViewController.h"
#import "ZCJuboShareViewController.h"
#import "ZCPullRefreshHeader.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCImageLoader.h"
#import "ZCImageViewerController.h"

static const CGFloat kJuboMargin = 12.0;
static const CGFloat kJuboAvatarSide = 40.0;
static const CGFloat kJuboGap = 6.0;

typedef struct {
    CGRect cardFrame;
    CGRect avatarFrame;
    CGRect nameFrame;
    CGRect timeFrame;
    CGRect contentFrame;
    CGRect imagesFrame;
    CGRect deleteFrame;
    CGRect actionsFrame;
    CGFloat actionSepY;
    CGFloat cellHeight;
    CGFloat imageSide;
    NSUInteger imageColumns;
} ZCJuboCellLayout;

static NSString *ZCJuboTimeString(NSDate *date) {
    if (!date) {
        return @"";
    }
    NSTimeInterval delta = [[NSDate date] timeIntervalSinceDate:date];
    if (delta < 0) delta = 0;
    if (delta < 60) return @"刚刚";
    if (delta < 3600) return [NSString stringWithFormat:@"%d 分钟前", (int)(delta / 60)];
    if (delta < 86400) return [NSString stringWithFormat:@"%d 小时前", (int)(delta / 3600)];
    if (delta < 86400 * 7) return [NSString stringWithFormat:@"%d 天前", (int)(delta / 86400)];
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        [formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
        [formatter setDateFormat:@"yyyy-MM-dd"];
    });
    return [formatter stringFromDate:date];
}

static UIColor *ZCJuboNameColor(void) {
    if (ZCIsFlatStyle()) return ZCIsDarkModeEnabled() ? ZCColorFromHex(0x7FA8F0) : ZCColorFromHex(0x576B95);
    return ZCIsDarkModeEnabled() ? ZCColorFromHex(0x6FA8FF) : ZCColorFromHex(0x235A9E);
}

static UIButton *ZCMakeJuboActionButton(NSString *title, BOOL liked) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    if (ZCIsFlatStyle()) {
        BOOL dark = ZCIsDarkModeEnabled();
        button.layer.cornerRadius = 6.0;
        button.layer.masksToBounds = YES;
        button.layer.borderWidth = 0.0;
        button.backgroundColor = liked ? [ZCWarningRedColor() colorWithAlphaComponent:0.12] :
            ZCColorFromHex(dark ? 0x35353A : 0xF2F4F8);
        button.titleLabel.font = [UIFont systemFontOfSize:13.0];
        UIColor *color = liked ? ZCWarningRedColor() : (dark ? ZCColorFromHex(0x7FA8F0) : ZCColorFromHex(0x576B95));
        [button setTitleColor:color forState:UIControlStateNormal];
    } else {
        ZCStyleSkeuoButton(button, liked ? 0x2E7CF6 : (ZCIsDarkModeEnabled() ? 0x4A4A52 : 0xF4F5F8), liked);
    }
    [button setTitle:title forState:UIControlStateNormal];
    return button;
}

static ZCJuboCellLayout ZCJuboComputeLayout(ZCJuboPost *post, CGFloat width, BOOL showDelete) {
    ZCJuboCellLayout layout;
    memset(&layout, 0, sizeof(layout));
    if (width <= 0) {
        width = 320.0;
    }
    CGFloat maxColumnWidth = MIN(width, 680.0);
    CGFloat cardX = floor((width - maxColumnWidth) / 2.0) + 10.0;
    CGFloat cardW = maxColumnWidth - 20.0;
    CGFloat innerX = cardX + 12.0;
    CGFloat innerW = MAX(60.0, cardW - 24.0);

    CGFloat topY = 8.0;
    layout.avatarFrame = CGRectMake(innerX, topY + 14.0, kJuboAvatarSide, kJuboAvatarSide);
    layout.deleteFrame = CGRectMake(innerX + innerW - 48.0, topY + 14.0, 48.0, 24.0);
    layout.nameFrame = CGRectMake(innerX + 52.0, topY + 13.0, MAX(40.0, innerW - 52.0 - (showDelete ? 52.0 : 4.0)), 20.0);
    layout.timeFrame = CGRectMake(innerX + 52.0, topY + 35.0, MAX(40.0, innerW - 52.0), 14.0);

    CGFloat y = topY + 62.0;
    NSString *text = post.content ?: @"";
    if (text.length > 0) {
        UIFont *font = [UIFont systemFontOfSize:ZCIsFlatStyle() ? 16.0 : 15.0];
        CGSize size = [text sizeWithFont:font
                       constrainedToSize:CGSizeMake(innerW, CGFLOAT_MAX)
                           lineBreakMode:NSLineBreakByWordWrapping];
        CGFloat textHeight = MAX(18.0, ceil(size.height));
        layout.contentFrame = CGRectMake(innerX, y, innerW, textHeight);
        y = CGRectGetMaxY(layout.contentFrame) + 8.0;
    }

    NSUInteger imageCount = post.images.count;
    if (imageCount > 0) {
        NSUInteger columns = imageCount == 1 ? 1 : 3;
        CGFloat gridLimit = MIN(innerW, 330.0);
        CGFloat side = imageCount == 1 ? MIN(180.0, innerW) : floor((gridLimit - 2.0 * kJuboGap) / 3.0);
        NSUInteger rows = (imageCount + columns - 1) / columns;
        layout.imageColumns = columns;
        layout.imageSide = side;
        layout.imagesFrame = CGRectMake(innerX, y, columns * side + (columns - 1) * kJuboGap,
                                        rows * side + (rows - 1) * kJuboGap);
        y = CGRectGetMaxY(layout.imagesFrame) + 12.0;
    }
    layout.actionSepY = y;
    y += 9.0;
    layout.actionsFrame = CGRectMake(innerX, y, innerW, 28.0);
    CGFloat bottom = CGRectGetMaxY(layout.actionsFrame) + 13.0;
    layout.cardFrame = CGRectMake(cardX, topY, cardW, bottom - topY);
    layout.cellHeight = bottom + 8.0;
    return layout;
}

@protocol ZCJuboCellDelegate <NSObject>
- (void)juboCell:(UITableViewCell *)cell didTapImageAtIndex:(NSUInteger)index;
- (void)juboCellDidTapDelete:(UITableViewCell *)cell;
- (void)juboCellDidTapLike:(UITableViewCell *)cell;
- (void)juboCellDidTapComment:(UITableViewCell *)cell;
- (void)juboCellDidTapShare:(UITableViewCell *)cell;
@end

@interface ZCJuboCell : UITableViewCell
@property (nonatomic, assign) id<ZCJuboCellDelegate> delegate;
@property (nonatomic, strong) ZCJuboPost *post;
- (void)configureWithPost:(ZCJuboPost *)post cellWidth:(CGFloat)width;
@end

@implementation ZCJuboCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    for (UIView *view in self.contentView.subviews) {
        [view removeFromSuperview];
    }
}

- (void)configureWithPost:(ZCJuboPost *)post cellWidth:(CGFloat)width {
    self.post = post;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.backgroundColor = [UIColor clearColor];
    for (UIView *view in self.contentView.subviews) {
        [view removeFromSuperview];
    }

    BOOL showDelete = post.mine;
    ZCJuboCellLayout layout = ZCJuboComputeLayout(post, width, showDelete);

    UIView *cardView = [[UIView alloc] initWithFrame:layout.cardFrame];
    if (ZCIsFlatStyle()) {
        cardView.backgroundColor = ZCSurfaceColor();
        cardView.layer.cornerRadius = 10.0;
        cardView.layer.masksToBounds = YES;
        cardView.layer.borderWidth = 0.0;
    } else {
        cardView.backgroundColor = [UIColor clearColor];
        cardView.layer.cornerRadius = 9.0;
        cardView.layer.masksToBounds = NO;
        cardView.layer.shadowColor = [UIColor blackColor].CGColor;
        cardView.layer.shadowOpacity = ZCIsDarkModeEnabled() ? 0.40f : 0.16f;
        cardView.layer.shadowOffset = CGSizeMake(0.0, 2.0);
        cardView.layer.shadowRadius = 3.0;
        UIImageView *cardBg = [[UIImageView alloc] initWithFrame:cardView.bounds];
        cardBg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        cardBg.image = ZCSkeuoCardBackgroundImage();
        [cardView addSubview:cardBg];
    }
    [self.contentView addSubview:cardView];

    UIView *avatarContainer = [[UIView alloc] initWithFrame:layout.avatarFrame];
    avatarContainer.backgroundColor = ZCAvatarColorForName(post.name);
    // iOS 6 用圆角矩形头像（接近经典图标造型），扁平系统保持圆形
    avatarContainer.layer.cornerRadius = ZCIsFlatStyle() ? kJuboAvatarSide / 2.0 : 8.0;
    avatarContainer.layer.masksToBounds = YES;
    avatarContainer.layer.borderWidth = ZCIsFlatStyle() ? 0.0 : 0.5;
    avatarContainer.layer.borderColor = [[UIColor colorWithWhite:0.0 alpha:0.22] CGColor];
    [self.contentView addSubview:avatarContainer];

    UILabel *initialLabel = [[UILabel alloc] initWithFrame:avatarContainer.bounds];
    initialLabel.backgroundColor = [UIColor clearColor];
    initialLabel.textColor = [UIColor whiteColor];
    initialLabel.font = [UIFont boldSystemFontOfSize:18.0];
    initialLabel.textAlignment = NSTextAlignmentCenter;
    initialLabel.text = ZCInitialForName(post.name);
    initialLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [avatarContainer addSubview:initialLabel];

    NSString *avatar = [post.avatar stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (avatar.length > 0) {
        UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:avatar maxPixelSize:kJuboAvatarSide * 2.0];
        if (cached) {
            UIImageView *avatarView = [[UIImageView alloc] initWithFrame:avatarContainer.bounds];
            avatarView.contentMode = UIViewContentModeScaleAspectFill;
            avatarView.image = cached;
            avatarView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [avatarContainer addSubview:avatarView];
            initialLabel.hidden = YES;
        } else {
            ZCWeakReference *weakContainer = [ZCWeakReference referenceWithObject:avatarContainer];
            ZCWeakReference *weakInitial = [ZCWeakReference referenceWithObject:initialLabel];
            [[ZCImageLoader sharedLoader] loadImageForContent:avatar maxPixelSize:kJuboAvatarSide * 2.0 completion:^(UIImage *image) {
                UIView *strongContainer = [weakContainer object];
                if (!image || !strongContainer) return;
                UIImageView *avatarView = [[UIImageView alloc] initWithFrame:strongContainer.bounds];
                avatarView.contentMode = UIViewContentModeScaleAspectFill;
                avatarView.image = image;
                avatarView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [strongContainer addSubview:avatarView];
                UILabel *strongInitial = [weakInitial object];
                strongInitial.hidden = YES;
            }];
        }
    }

    UILabel *nameLabel = [[UILabel alloc] initWithFrame:layout.nameFrame];
    nameLabel.backgroundColor = [UIColor clearColor];
    nameLabel.textColor = ZCJuboNameColor();
    nameLabel.font = [UIFont boldSystemFontOfSize:15.0];
    nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    nameLabel.text = post.name.length > 0 ? post.name : @"匿名";
    [self.contentView addSubview:nameLabel];

    UILabel *timeLabel = [[UILabel alloc] initWithFrame:layout.timeFrame];
    timeLabel.backgroundColor = [UIColor clearColor];
    timeLabel.textColor = ZCMutedTextColor();
    timeLabel.font = [UIFont systemFontOfSize:12.0];
    timeLabel.text = ZCJuboTimeString(post.createdAt);
    [self.contentView addSubview:timeLabel];

    if (post.content.length > 0) {
        UILabel *contentLabel = [[UILabel alloc] initWithFrame:layout.contentFrame];
        contentLabel.backgroundColor = [UIColor clearColor];
        contentLabel.textColor = ZCTextColor();
        contentLabel.font = [UIFont systemFontOfSize:ZCIsFlatStyle() ? 16.0 : 15.0];
        contentLabel.numberOfLines = 0;
        contentLabel.lineBreakMode = NSLineBreakByWordWrapping;
        contentLabel.text = post.content;
        [self.contentView addSubview:contentLabel];
    }

    NSUInteger columns = layout.imageColumns > 0 ? layout.imageColumns : 3;
    for (NSUInteger i = 0; i < post.images.count; i++) {
        NSUInteger row = i / columns;
        NSUInteger col = i % columns;
        CGRect frame = CGRectMake(layout.imagesFrame.origin.x + col * (layout.imageSide + kJuboGap),
                                  layout.imagesFrame.origin.y + row * (layout.imageSide + kJuboGap),
                                  layout.imageSide, layout.imageSide);
        UIView *thumb = [[UIView alloc] initWithFrame:frame];
        thumb.backgroundColor = ZCSeparatorColor();
        thumb.layer.cornerRadius = 4.0;
        thumb.layer.masksToBounds = YES;
        thumb.userInteractionEnabled = YES;
        thumb.tag = (NSInteger)i;
        [self.contentView addSubview:thumb];

        NSString *url = [post.images objectAtIndex:i];
        UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:url maxPixelSize:layout.imageSide * 2.0];
        if (cached) {
            UIImageView *imageView = [[UIImageView alloc] initWithFrame:thumb.bounds];
            imageView.contentMode = UIViewContentModeScaleAspectFill;
            imageView.image = cached;
            imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [thumb addSubview:imageView];
        } else {
            ZCWeakReference *weakThumb = [ZCWeakReference referenceWithObject:thumb];
            [[ZCImageLoader sharedLoader] loadImageForContent:url maxPixelSize:layout.imageSide * 2.0 completion:^(UIImage *image) {
                UIView *strongThumb = [weakThumb object];
                if (!image || !strongThumb) return;
                UIImageView *imageView = [[UIImageView alloc] initWithFrame:strongThumb.bounds];
                imageView.contentMode = UIViewContentModeScaleAspectFill;
                imageView.image = image;
                imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [strongThumb addSubview:imageView];
            }];
        }
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(imageTapped:)];
        [thumb addGestureRecognizer:tap];
    }

    if (ZCIsFlatStyle()) {
        UIView *actionSep = [[UIView alloc] initWithFrame:CGRectMake(layout.actionsFrame.origin.x, layout.actionSepY, layout.actionsFrame.size.width, 0.5)];
        actionSep.backgroundColor = [ZCSeparatorColor() colorWithAlphaComponent:0.7];
        [self.contentView addSubview:actionSep];
    }

    CGFloat ax = layout.actionsFrame.origin.x;
    CGFloat ay = layout.actionsFrame.origin.y;
    CGFloat aw = layout.actionsFrame.size.width;
    CGFloat bw = floor((aw - 16.0) / 3.0);
    NSString *likeTitle = post.liked ? (post.likes > 0 ? [NSString stringWithFormat:@"已赞 %ld", (long)post.likes] : @"已赞")
                                     : (post.likes > 0 ? [NSString stringWithFormat:@"赞 %ld", (long)post.likes] : @"赞");
    UIButton *likeBtn = ZCMakeJuboActionButton(likeTitle, post.liked);
    likeBtn.frame = CGRectMake(ax, ay, bw, 28.0);
    [likeBtn addTarget:self action:@selector(likeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:likeBtn];

    UIButton *commentBtn = ZCMakeJuboActionButton(post.commentsCount > 0 ? [NSString stringWithFormat:@"评论 %ld", (long)post.commentsCount] : @"评论", NO);
    commentBtn.frame = CGRectMake(ax + bw + 8.0, ay, bw, 28.0);
    [commentBtn addTarget:self action:@selector(commentTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:commentBtn];

    UIButton *shareBtn = ZCMakeJuboActionButton(@"转发", NO);
    shareBtn.frame = CGRectMake(ax + 2.0 * (bw + 8.0), ay, MAX(40.0, aw - 2.0 * (bw + 8.0)), 28.0);
    [shareBtn addTarget:self action:@selector(shareTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:shareBtn];

    if (showDelete) {
        UIButton *deleteButton = [UIButton buttonWithType:UIButtonTypeCustom];
        deleteButton.frame = layout.deleteFrame;
        deleteButton.titleLabel.font = [UIFont systemFontOfSize:12.0];
        [deleteButton setTitle:@"删除" forState:UIControlStateNormal];
        [deleteButton setTitleColor:ZCWarningRedColor() forState:UIControlStateNormal];
        [deleteButton addTarget:self action:@selector(deleteTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:deleteButton];
    }
}

- (void)imageTapped:(UITapGestureRecognizer *)gesture {
    NSUInteger index = (NSUInteger)gesture.view.tag;
    if ([self.delegate respondsToSelector:@selector(juboCell:didTapImageAtIndex:)]) {
        [self.delegate juboCell:self didTapImageAtIndex:index];
    }
}

- (void)deleteTapped {
    if ([self.delegate respondsToSelector:@selector(juboCellDidTapDelete:)]) {
        [self.delegate juboCellDidTapDelete:self];
    }
}

- (void)likeTapped {
    if ([self.delegate respondsToSelector:@selector(juboCellDidTapLike:)]) {
        [self.delegate juboCellDidTapLike:self];
    }
}

- (void)commentTapped {
    if ([self.delegate respondsToSelector:@selector(juboCellDidTapComment:)]) {
        [self.delegate juboCellDidTapComment:self];
    }
}

- (void)shareTapped {
    if ([self.delegate respondsToSelector:@selector(juboCellDidTapShare:)]) {
        [self.delegate juboCellDidTapShare:self];
    }
}

@end

@interface ZCJuboViewController () <UITableViewDataSource, UITableViewDelegate, ZCJuboCellDelegate, UIActionSheetDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSMutableArray *posts;
@property (nonatomic, strong) NSMutableDictionary *heightCache;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIView *footerView;
@property (nonatomic, strong) UIActivityIndicatorView *footerSpinner;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL loadedOnce;
@property (nonatomic, copy) NSString *minID;
@property (nonatomic, copy) NSString *pendingDeleteID;
@property (nonatomic, strong) ZCPullRefreshHeader *pullHeader;
@property (nonatomic, strong) NSMutableSet *likingIDs;
@end

@implementation ZCJuboViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"巨博";
    self.posts = [NSMutableArray array];
    self.heightCache = [NSMutableDictionary dictionary];
    self.minID = @"";
    self.hasMore = YES;
    self.likingIDs = [NSMutableSet set];

    UIBarButtonItem *compose = [[UIBarButtonItem alloc] initWithTitle:@"发布"
                                                                style:UIBarButtonItemStyleBordered
                                                               target:self
                                                               action:@selector(composeTapped)];
    UIBarButtonItem *refresh = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                                style:UIBarButtonItemStyleBordered
                                                               target:self
                                                               action:@selector(refreshTapped)];
    if ([self.navigationItem respondsToSelector:@selector(setRightBarButtonItems:)]) {
        self.navigationItem.rightBarButtonItems = @[compose, refresh];
    } else {
        UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 100.0, 32.0)];
        UIButton *composeButton = [UIButton buttonWithType:UIButtonTypeCustom];
        composeButton.frame = CGRectMake(0.0, 0.0, 46.0, 32.0);
        composeButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
        [composeButton setTitle:@"发布" forState:UIControlStateNormal];
        [composeButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [composeButton addTarget:self action:@selector(composeTapped) forControlEvents:UIControlEventTouchUpInside];
        [container addSubview:composeButton];
        UIButton *refreshButton = [UIButton buttonWithType:UIButtonTypeCustom];
        refreshButton.frame = CGRectMake(54.0, 0.0, 46.0, 32.0);
        refreshButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
        [refreshButton setTitle:@"刷新" forState:UIControlStateNormal];
        [refreshButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [refreshButton addTarget:self action:@selector(refreshTapped) forControlEvents:UIControlEventTouchUpInside];
        [container addSubview:refreshButton];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:container];
    }

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = ZCLightBackgroundColor();
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    [self.view addSubview:self.tableView];

    // 下拉回弹刷新
    self.pullHeader = [[ZCPullRefreshHeader alloc] initWithScrollView:self.tableView];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    self.pullHeader.action = ^{
        [[weakSelf object] reloadJubo];
    };

    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.text = @"还没有人发过，来写第一条吧";
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    [self setupFooterView];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];

    [self applyTheme];
    [self reloadJubo];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyTheme];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.emptyLabel.frame = CGRectMake(24.0, self.view.bounds.size.height / 2.0 - 20.0,
                                       self.view.bounds.size.width - 48.0, 40.0);
    [self layoutFooterView];
}

#pragma mark - Theme

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.moreButton.layer.cornerRadius = 6.0;
    self.moreButton.layer.masksToBounds = YES;
    if (ZCIsFlatStyle()) {
        [self.moreButton setBackgroundImage:nil forState:UIControlStateNormal];
        self.moreButton.backgroundColor = ZCSurfaceColor();
        self.moreButton.layer.borderWidth = 0.5;
        self.moreButton.layer.borderColor = [ZCSeparatorColor() CGColor];
        [self.moreButton setTitleColor:ZCPrimaryBlueColor() forState:UIControlStateNormal];
        self.moreButton.titleLabel.font = [UIFont systemFontOfSize:13.0];
    } else {
        ZCStyleSkeuoButton(self.moreButton, ZCIsDarkModeEnabled() ? 0x4A4A52 : 0xF4F5F8, NO);
    }
    [self.pullHeader applyTheme];
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    ZCApplyTabBarAppearance(self.tabBarController.tabBar);
    [self.tableView reloadData];
}

#pragma mark - Footer

- (void)setupFooterView {
    self.footerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 44.0)];
    self.footerSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    self.footerSpinner.hidesWhenStopped = YES;
    [self.footerView addSubview:self.footerSpinner];
    self.moreButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    [self.moreButton setTitle:@"加载更多" forState:UIControlStateNormal];
    [self.moreButton addTarget:self action:@selector(loadMore) forControlEvents:UIControlEventTouchUpInside];
    [self.footerView addSubview:self.moreButton];
    self.tableView.tableFooterView = self.footerView;
}

- (void)layoutFooterView {
    CGFloat width = self.tableView.bounds.size.width;
    self.footerView.frame = CGRectMake(0, 0, width, 44.0);
    self.footerSpinner.center = CGPointMake(width / 2.0 - 60.0, 22.0);
    self.moreButton.frame = CGRectMake(width / 2.0 - 60.0, 6.0, 120.0, 32.0);
}

- (void)updateFooterState {
    if (self.loading) {
        [self.footerSpinner startAnimating];
        self.moreButton.hidden = YES;
    } else {
        [self.footerSpinner stopAnimating];
        self.moreButton.hidden = !self.hasMore;
    }
    if (!self.hasMore && !self.loading) {
        self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    } else {
        self.tableView.tableFooterView = self.footerView;
    }
}

#pragma mark - Data loading

- (void)refreshTapped {
    [self reloadJubo];
}

- (void)reloadJubo {
    [self loadJuboReset:YES];
}

- (void)loadMore {
    [self loadJuboReset:NO];
}

- (void)loadJuboReset:(BOOL)reset {
    if (self.loading) {
        // 正在加载时若用户再次下拉，及时结束刷新态，避免头部一直转圈
        [self.pullHeader endRefreshing];
        return;
    }
    if (!reset && !self.hasMore) return;
    self.loading = YES;
    [self updateFooterState];

    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) {
        self.loading = NO;
        [self updateFooterState];
        [self.pullHeader endRefreshing];
        return;
    }
    NSString *beforeID = reset ? nil : self.minID;
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service fetchJuboListBeforeID:beforeID completion:^(NSArray *posts, BOOL hasMore, NSError *error) {
        ZCJuboViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        strongSelf.loading = NO;
        if (error) {
            [strongSelf updateFooterState];
            [strongSelf.pullHeader endRefreshing];
            ZCShowAlert(@"加载失败", error.localizedDescription ?: @"无法获取巨博列表");
            return;
        }
        if (reset) {
            [strongSelf.posts removeAllObjects];
            [strongSelf.heightCache removeAllObjects];
            strongSelf.minID = @"";
        }
        NSArray *items = posts ?: @[];
        for (ZCJuboPost *post in items) {
            if (![post isKindOfClass:[ZCJuboPost class]]) continue;
            [strongSelf.posts addObject:post];
            NSInteger postID = [post.postID integerValue];
            if (postID > 0 && (strongSelf.minID.length == 0 || postID < [strongSelf.minID integerValue])) {
                strongSelf.minID = [NSString stringWithFormat:@"%ld", (long)postID];
            }
        }
        strongSelf.hasMore = hasMore;
        strongSelf.loadedOnce = YES;
        [strongSelf.pullHeader endRefreshing];
        strongSelf.emptyLabel.hidden = strongSelf.posts.count > 0;
        [strongSelf updateFooterState];
        [strongSelf.tableView reloadData];
    }];
}

#pragma mark - Compose

- (void)composeTapped {
    ZCJuboComposeViewController *compose = [[ZCJuboComposeViewController alloc] init];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    compose.completion = ^(BOOL published) {
        ZCJuboViewController *strongSelf = [weakSelf object];
        if (strongSelf && published) {
            [strongSelf reloadJubo];
        }
    };
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:compose];
    ZCApplyNavigationBarAppearance(navigation.navigationBar);
    if ([self respondsToSelector:@selector(presentViewController:animated:completion:)]) {
        [self presentViewController:navigation animated:YES completion:nil];
    } else {
        [self presentModalViewController:navigation animated:YES];
    }
}

#pragma mark - Delete

- (void)deletePostWithID:(NSString *)postID {
    if (postID.length == 0) return;
    self.pendingDeleteID = postID;
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"删除这条动态？"
                                                        delegate:self
                                               cancelButtonTitle:@"取消"
                                          destructiveButtonTitle:@"删除"
                                               otherButtonTitles:nil];
    ZCShowActionSheet(sheet, self.view);
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex != actionSheet.destructiveButtonIndex) {
        self.pendingDeleteID = nil;
        return;
    }
    NSString *postID = self.pendingDeleteID;
    self.pendingDeleteID = nil;
    if (postID.length == 0) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    [ZCHUD showWithText:@"删除中…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service deleteJuboWithID:postID completion:^(NSError *error) {
        ZCJuboViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        if (error) {
            [ZCHUD hide];
            ZCShowAlert(@"删除失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        NSMutableArray *toRemove = [NSMutableArray array];
        for (ZCJuboPost *post in strongSelf.posts) {
            if ([post.postID isEqualToString:postID]) {
                [toRemove addObject:post];
            }
        }
        [strongSelf.posts removeObjectsInArray:toRemove];
        [strongSelf.heightCache removeAllObjects];
        strongSelf.emptyLabel.hidden = strongSelf.posts.count > 0;
        [strongSelf.tableView reloadData];
        [ZCHUD showToastWithText:@"已删除"];
    }];
}

#pragma mark - ZCJuboCellDelegate

- (void)juboCell:(UITableViewCell *)cell didTapImageAtIndex:(NSUInteger)index {
    NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
    if (!indexPath || (NSUInteger)indexPath.row >= self.posts.count) return;
    ZCJuboPost *post = [self.posts objectAtIndex:(NSUInteger)indexPath.row];
    if (index >= post.images.count) return;
    NSString *url = [post.images objectAtIndex:index];
    ZCImageViewerController *viewer = [[ZCImageViewerController alloc] initWithContent:url title:@"图片"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:viewer];
    ZCApplyNavigationBarAppearance(nav.navigationBar);
    ZCPresentModalController(self, nav, YES);
}

- (void)juboCellDidTapDelete:(UITableViewCell *)cell {
    NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
    if (!indexPath || (NSUInteger)indexPath.row >= self.posts.count) return;
    ZCJuboPost *post = [self.posts objectAtIndex:(NSUInteger)indexPath.row];
    [self deletePostWithID:post.postID];
}

#pragma mark - 下拉刷新转发

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [self.pullHeader scrollViewDidScroll:scrollView];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    [self.pullHeader scrollViewDidEndDragging:scrollView willDecelerate:decelerate];
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.posts.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ((NSUInteger)indexPath.row >= self.posts.count) return 60.0;
    ZCJuboPost *post = [self.posts objectAtIndex:(NSUInteger)indexPath.row];
    CGFloat width = tableView.bounds.size.width;
    NSString *key = [NSString stringWithFormat:@"%@-%lx-%lu-%d-%.1f", post.postID ?: @"",
                     (unsigned long)[(post.content ?: @"") hash],
                     (unsigned long)post.images.count, post.mine ? 1 : 0, width];
    NSNumber *cached = [self.heightCache objectForKey:key];
    if (cached) return [cached doubleValue];
    ZCJuboCellLayout layout = ZCJuboComputeLayout(post, width, post.mine);
    [self.heightCache setObject:@(layout.cellHeight) forKey:key];
    return layout.cellHeight;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"ZCJuboCell";
    ZCJuboCell *cell = (ZCJuboCell *)[tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[ZCJuboCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    }
    cell.delegate = self;
    ZCJuboPost *post = [self.posts objectAtIndex:(NSUInteger)indexPath.row];
    [cell configureWithPost:post cellWidth:tableView.bounds.size.width];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ((NSUInteger)indexPath.row >= self.posts.count) return;
    [self openDetailForPost:[self.posts objectAtIndex:(NSUInteger)indexPath.row]];
}

#pragma mark - Like / Detail / Share

- (void)openDetailForPost:(ZCJuboPost *)post {
    ZCJuboDetailViewController *detail = [[ZCJuboDetailViewController alloc] initWithPost:post];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    detail.onPostUpdated = ^(ZCJuboPost *updated) {
        ZCJuboViewController *strongSelf = [weakSelf object];
        if (!strongSelf || !updated) return;
        for (NSUInteger i = 0; i < strongSelf.posts.count; i++) {
            ZCJuboPost *item = [strongSelf.posts objectAtIndex:i];
            if ([item.postID isEqualToString:updated.postID]) {
                item.liked = updated.liked;
                item.likes = updated.likes;
                item.commentsCount = updated.commentsCount;
                NSIndexPath *path = [NSIndexPath indexPathForRow:(NSInteger)i inSection:0];
                [strongSelf.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
                break;
            }
        }
    };
    detail.onPostDeleted = ^(NSString *deletedID) {
        ZCJuboViewController *strongSelf = [weakSelf object];
        if (!strongSelf || deletedID.length == 0) return;
        NSMutableArray *remove = [NSMutableArray array];
        for (ZCJuboPost *item in strongSelf.posts) {
            if ([item.postID isEqualToString:deletedID]) [remove addObject:item];
        }
        [strongSelf.posts removeObjectsInArray:remove];
        [strongSelf.heightCache removeAllObjects];
        strongSelf.emptyLabel.hidden = strongSelf.posts.count > 0;
        [strongSelf.tableView reloadData];
    };
    [self.navigationController pushViewController:detail animated:YES];
}

- (void)presentShareForPost:(ZCJuboPost *)post {
    ZCJuboShareViewController *share = [[ZCJuboShareViewController alloc] initWithPost:post];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:share];
    ZCApplyNavigationBarAppearance(nav.navigationBar);
    ZCPresentModalController(self, nav, YES);
}

- (void)juboCellDidTapLike:(UITableViewCell *)cell {
    NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
    if (!indexPath || (NSUInteger)indexPath.row >= self.posts.count) return;
    ZCJuboPost *post = [self.posts objectAtIndex:(NSUInteger)indexPath.row];
    if (post.postID.length == 0 || [self.likingIDs containsObject:post.postID]) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    [self.likingIDs addObject:post.postID];
    BOOL wasLiked = post.liked;
    NSInteger wasLikes = post.likes;
    post.liked = !wasLiked;
    post.likes = MAX(0, wasLikes + (wasLiked ? -1 : 1));
    [self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service likeJuboWithID:post.postID completion:^(BOOL liked, NSInteger likes, NSError *error) {
        ZCJuboViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        [strongSelf.likingIDs removeObject:post.postID];
        if (error) {
            post.liked = wasLiked;
            post.likes = wasLikes;
            [ZCHUD showToastWithText:error.localizedDescription ?: @"操作失败"];
        } else {
            post.liked = liked;
            post.likes = likes;
        }
        for (NSUInteger i = 0; i < strongSelf.posts.count; i++) {
            ZCJuboPost *item = [strongSelf.posts objectAtIndex:i];
            if ([item.postID isEqualToString:post.postID]) {
                NSIndexPath *current = [NSIndexPath indexPathForRow:(NSInteger)i inSection:0];
                [strongSelf.tableView reloadRowsAtIndexPaths:@[current] withRowAnimation:UITableViewRowAnimationNone];
                break;
            }
        }
    }];
}

- (void)juboCellDidTapComment:(UITableViewCell *)cell {
    NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
    if (!indexPath || (NSUInteger)indexPath.row >= self.posts.count) return;
    [self openDetailForPost:[self.posts objectAtIndex:(NSUInteger)indexPath.row]];
}

- (void)juboCellDidTapShare:(UITableViewCell *)cell {
    NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
    if (!indexPath || (NSUInteger)indexPath.row >= self.posts.count) return;
    [self presentShareForPost:[self.posts objectAtIndex:(NSUInteger)indexPath.row]];
}

@end
