#import "ZCJuboViewController.h"
#import "ZCJuboPost.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCImageLoader.h"
#import "ZCImageViewerController.h"

static const CGFloat kJuboMargin = 12.0;
static const CGFloat kJuboAvatarSide = 40.0;
static const CGFloat kJuboGap = 8.0;
static const CGFloat kJuboComposePanelHeight = 220.0;

typedef struct {
    CGRect avatarFrame;
    CGRect nameFrame;
    CGRect timeFrame;
    CGRect contentFrame;
    CGRect imagesFrame;
    CGRect deleteFrame;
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
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
    [formatter setDateFormat:@"yyyy-MM-dd"];
    return [formatter stringFromDate:date];
}

static ZCJuboCellLayout ZCJuboComputeLayout(ZCJuboPost *post, CGFloat width, BOOL showDelete) {
    ZCJuboCellLayout layout;
    memset(&layout, 0, sizeof(layout));
    if (width <= 0) {
        width = 320.0;
    }
    CGFloat contentX = kJuboMargin + kJuboAvatarSide + kJuboGap;
    CGFloat contentW = MAX(40.0, width - contentX - kJuboMargin);
    layout.avatarFrame = CGRectMake(kJuboMargin, 10.0, kJuboAvatarSide, kJuboAvatarSide);
    layout.nameFrame = CGRectMake(contentX, 8.0, contentW - 52.0, 18.0);
    layout.timeFrame = CGRectMake(contentX, 27.0, contentW, 15.0);
    if (showDelete) {
        layout.deleteFrame = CGRectMake(width - kJuboMargin - 46.0, 9.0, 46.0, 20.0);
    }

    CGFloat y = 47.0;
    NSString *text = post.content ?: @"";
    if (text.length > 0) {
        UIFont *font = [UIFont systemFontOfSize:14.0];
        CGSize size = [text sizeWithFont:font
                       constrainedToSize:CGSizeMake(contentW, CGFLOAT_MAX)
                           lineBreakMode:NSLineBreakByWordWrapping];
        CGFloat textHeight = MAX(17.0, ceil(size.height));
        layout.contentFrame = CGRectMake(contentX, y, contentW, textHeight);
        y += textHeight + 8.0;
    }

    NSUInteger imageCount = post.images.count;
    if (imageCount > 0) {
        NSUInteger columns = imageCount == 1 ? 1 : 3;
        CGFloat side = imageCount == 1 ? 120.0 : floor((contentW - 2.0 * kJuboGap) / 3.0);
        NSUInteger rows = (imageCount + columns - 1) / columns;
        layout.imageColumns = columns;
        layout.imageSide = side;
        layout.imagesFrame = CGRectMake(contentX, y, columns * side + (columns - 1) * kJuboGap,
                                        rows * side + (rows - 1) * kJuboGap);
        y = CGRectGetMaxY(layout.imagesFrame) + 8.0;
    }
    layout.cellHeight = MAX(y, CGRectGetMaxY(layout.avatarFrame) + 10.0);
    return layout;
}

@protocol ZCJuboCellDelegate <NSObject>
- (void)juboCell:(UITableViewCell *)cell didTapImageAtIndex:(NSUInteger)index;
- (void)juboCellDidTapDelete:(UITableViewCell *)cell;
@end

@interface ZCJuboCell : UITableViewCell
@property (nonatomic, weak) id<ZCJuboCellDelegate> delegate;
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
    for (UIView *view in self.contentView.subviews) {
        [view removeFromSuperview];
    }

    BOOL showDelete = post.mine;
    ZCJuboCellLayout layout = ZCJuboComputeLayout(post, width, showDelete);

    UIView *avatarContainer = [[UIView alloc] initWithFrame:layout.avatarFrame];
    avatarContainer.backgroundColor = ZCAvatarColorForName(post.name);
    // iOS 6 用圆角矩形头像（接近经典图标造型），扁平系统保持圆形
    avatarContainer.layer.cornerRadius = ZCIsFlatStyle() ? kJuboAvatarSide / 2.0 : 8.0;
    avatarContainer.layer.masksToBounds = YES;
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
            __weak UIView *weakContainer = avatarContainer;
            __weak UILabel *weakInitial = initialLabel;
            [[ZCImageLoader sharedLoader] loadImageForContent:avatar maxPixelSize:kJuboAvatarSide * 2.0 completion:^(UIImage *image) {
                UIView *strongContainer = weakContainer;
                if (!image || !strongContainer) return;
                UIImageView *avatarView = [[UIImageView alloc] initWithFrame:strongContainer.bounds];
                avatarView.contentMode = UIViewContentModeScaleAspectFill;
                avatarView.image = image;
                avatarView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [strongContainer addSubview:avatarView];
                weakInitial.hidden = YES;
            }];
        }
    }

    UILabel *nameLabel = [[UILabel alloc] initWithFrame:layout.nameFrame];
    nameLabel.backgroundColor = [UIColor clearColor];
    nameLabel.textColor = ZCTextColor();
    nameLabel.font = [UIFont boldSystemFontOfSize:14.0];
    nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    nameLabel.text = post.name.length > 0 ? post.name : @"匿名";
    [self.contentView addSubview:nameLabel];

    UILabel *timeLabel = [[UILabel alloc] initWithFrame:layout.timeFrame];
    timeLabel.backgroundColor = [UIColor clearColor];
    timeLabel.textColor = ZCMutedTextColor();
    timeLabel.font = [UIFont systemFontOfSize:11.0];
    timeLabel.text = ZCJuboTimeString(post.createdAt);
    [self.contentView addSubview:timeLabel];

    if (post.content.length > 0) {
        UILabel *contentLabel = [[UILabel alloc] initWithFrame:layout.contentFrame];
        contentLabel.backgroundColor = [UIColor clearColor];
        contentLabel.textColor = ZCTextColor();
        contentLabel.font = [UIFont systemFontOfSize:14.0];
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
            __weak UIView *weakThumb = thumb;
            [[ZCImageLoader sharedLoader] loadImageForContent:url maxPixelSize:layout.imageSide * 2.0 completion:^(UIImage *image) {
                UIView *strongThumb = weakThumb;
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

@end

@interface ZCJuboViewController () <UITableViewDataSource, UITableViewDelegate, ZCJuboCellDelegate, UIActionSheetDelegate, UITextViewDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSMutableArray *posts;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIView *footerView;
@property (nonatomic, strong) UIActivityIndicatorView *footerSpinner;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL loadedOnce;
@property (nonatomic, copy) NSString *minID;
@property (nonatomic, copy) NSString *pendingDeleteID;

@property (nonatomic, strong) UIView *composeOverlay;
@property (nonatomic, strong) UIView *composePanel;
@property (nonatomic, strong) UITextView *composeTextView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UIBarButtonItem *publishButton;
@property (nonatomic, assign) CGFloat keyboardHeight;
@property (nonatomic, assign) BOOL composing;
@property (nonatomic, assign) BOOL publishing;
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
    self.minID = @"";
    self.hasMore = YES;

    UIBarButtonItem *compose = [[UIBarButtonItem alloc] initWithTitle:@"发布"
                                                                style:UIBarButtonItemStyleBordered
                                                               target:self
                                                               action:@selector(composeTapped)];
    UIBarButtonItem *refresh = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                                style:UIBarButtonItemStyleBordered
                                                               target:self
                                                               action:@selector(refreshTapped)];
    self.navigationItem.rightBarButtonItems = @[compose, refresh];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    [self.view addSubview:self.tableView];

    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.text = @"还没有人发过，来写第一条吧";
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    [self setupFooterView];
    [self setupComposePanel];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification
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
    [self layoutComposePanelAnimated:NO];
}

#pragma mark - Theme

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.composePanel.backgroundColor = ZCSurfaceColor();
    self.composeTextView.backgroundColor = ZCSurfaceColor();
    self.composeTextView.textColor = ZCTextColor();
    self.composeTextView.layer.borderColor = ZCSeparatorColor().CGColor;
    UIView *hairline = [self.composePanel viewWithTag:9101];
    hairline.backgroundColor = ZCSeparatorColor();
    self.placeholderLabel.textColor = ZCMutedTextColor();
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
    self.moreButton.frame = CGRectMake(width / 2.0 - 40.0, 6.0, 100.0, 32.0);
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
    if (self.loading) return;
    if (!reset && !self.hasMore) return;
    self.loading = YES;
    [self updateFooterState];

    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) {
        self.loading = NO;
        [self updateFooterState];
        return;
    }
    NSString *beforeID = reset ? nil : self.minID;
    __weak ZCJuboViewController *weakSelf = self;
    [service fetchJuboListBeforeID:beforeID completion:^(NSArray *posts, BOOL hasMore, NSError *error) {
        ZCJuboViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.loading = NO;
        if (error) {
            [strongSelf updateFooterState];
            ZCShowAlert(@"加载失败", error.localizedDescription ?: @"无法获取巨博列表");
            return;
        }
        if (reset) {
            [strongSelf.posts removeAllObjects];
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
        strongSelf.emptyLabel.hidden = strongSelf.posts.count > 0;
        [strongSelf updateFooterState];
        [strongSelf.tableView reloadData];
    }];
}

#pragma mark - Compose

- (void)setupComposePanel {
    self.composeOverlay = [[UIView alloc] initWithFrame:self.view.bounds];
    self.composeOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.composeOverlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.35];
    self.composeOverlay.hidden = YES;
    UITapGestureRecognizer *dismissTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeCompose)];
    dismissTap.delegate = self;
    [self.composeOverlay addGestureRecognizer:dismissTap];
    [self.view addSubview:self.composeOverlay];

    self.composePanel = [[UIView alloc] initWithFrame:CGRectMake(0, self.view.bounds.size.height, self.view.bounds.size.width, kJuboComposePanelHeight)];
    self.composePanel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    self.composePanel.backgroundColor = ZCSurfaceColor();
    [self.composeOverlay addSubview:self.composePanel];

    UIToolbar *bar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 44.0)];
    bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIBarButtonItem *cancel = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                               style:UIBarButtonItemStyleBordered
                                                              target:self
                                                              action:@selector(closeCompose)];
    UIBarButtonItem *spacer = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                                             target:nil
                                                                             action:nil];
    UIBarButtonItem *title = [[UIBarButtonItem alloc] initWithTitle:@"发巨博"
                                                              style:UIBarButtonItemStylePlain
                                                             target:nil
                                                             action:nil];
    UIBarButtonItem *publish = [[UIBarButtonItem alloc] initWithTitle:@"发布"
                                                                style:UIBarButtonItemStyleDone
                                                               target:self
                                                               action:@selector(publishTapped)];
    self.publishButton = publish;
    [bar setItems:@[cancel, spacer, title, spacer, publish] animated:NO];
    [self.composePanel addSubview:bar];

    // 面板顶部分隔线，iOS 6 下增强拟物层次
    UIView *hairline = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 1.0)];
    hairline.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    hairline.backgroundColor = ZCSeparatorColor();
    hairline.tag = 9101;
    [self.composePanel addSubview:hairline];

    self.composeTextView = [[UITextView alloc] initWithFrame:CGRectMake(10.0, 48.0, self.view.bounds.size.width - 20.0, kJuboComposePanelHeight - 58.0)];
    self.composeTextView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.composeTextView.backgroundColor = ZCSurfaceColor();
    self.composeTextView.textColor = ZCTextColor();
    self.composeTextView.font = [UIFont systemFontOfSize:15.0];
    if (!ZCIsFlatStyle()) {
        // iOS 6：输入框加描边和圆角，贴近经典拟物输入框样式
        self.composeTextView.layer.cornerRadius = 6.0;
        self.composeTextView.layer.borderWidth = 1.0;
        self.composeTextView.layer.borderColor = ZCSeparatorColor().CGColor;
        self.composeTextView.clipsToBounds = YES;
    }
    self.composeTextView.delegate = self;
    [self.composePanel addSubview:self.composeTextView];

    self.placeholderLabel = [[UILabel alloc] initWithFrame:CGRectMake(6.0, 6.0, self.composeTextView.bounds.size.width - 12.0, 24.0)];
    self.placeholderLabel.backgroundColor = [UIColor clearColor];
    self.placeholderLabel.textColor = ZCMutedTextColor();
    self.placeholderLabel.font = [UIFont systemFontOfSize:15.0];
    self.placeholderLabel.text = @"写点什么…";
    [self.composeTextView addSubview:self.placeholderLabel];
}

- (void)composeTapped {
    self.composeTextView.text = @"";
    self.placeholderLabel.hidden = NO;
    self.publishing = NO;
    self.publishButton.enabled = YES;
    self.composing = YES;
    self.composeOverlay.hidden = NO;
    [self layoutComposePanelAnimated:YES];
    [self.composeTextView becomeFirstResponder];
}

- (void)closeCompose {
    if (self.publishing) return; // 发布中不允许关闭，避免状态错乱
    [self.composeTextView resignFirstResponder];
    self.composing = NO;
    self.keyboardHeight = 0;
    [UIView animateWithDuration:0.2 animations:^{
        self.composePanel.frame = CGRectMake(0, self.view.bounds.size.height, self.view.bounds.size.width, kJuboComposePanelHeight);
    } completion:^(BOOL finished) {
        if (!self.composing) {
            self.composeOverlay.hidden = YES;
        }
    }];
}

- (void)forceCloseCompose {
    self.publishing = NO;
    self.publishButton.enabled = YES;
    [self.composeTextView resignFirstResponder];
    self.composing = NO;
    self.keyboardHeight = 0;
    [UIView animateWithDuration:0.2 animations:^{
        self.composePanel.frame = CGRectMake(0, self.view.bounds.size.height, self.view.bounds.size.width, kJuboComposePanelHeight);
    } completion:^(BOOL finished) {
        if (!self.composing) {
            self.composeOverlay.hidden = YES;
        }
    }];
}

- (void)publishTapped {
    if (self.publishing) return; // 防止连点造成重复发布
    NSString *text = [self.composeTextView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (text.length == 0) {
        [ZCHUD showToastWithText:@"写点什么再发布"];
        return;
    }
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) {
        ZCShowAlert(@"无法发布", @"当前未连接，请稍后重试");
        return;
    }
    self.publishing = YES;
    self.publishButton.enabled = NO;
    [self.composeTextView resignFirstResponder];
    [ZCHUD showWithText:@"发布中…"];
    __weak ZCJuboViewController *weakSelf = self;
    [service postJuboContent:text completion:^(NSError *error) {
        ZCJuboViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error) {
            strongSelf.publishing = NO;
            strongSelf.publishButton.enabled = YES;
            [ZCHUD hide];
            ZCShowAlert(@"发布失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        [strongSelf forceCloseCompose];
        [ZCHUD showToastWithText:@"已发布"];
        [strongSelf reloadJubo];
    }];
}

#pragma mark - Keyboard

- (void)keyboardWillShow:(NSNotification *)notification {
    if (!self.composing) return;
    CGRect keyboardFrame = [notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    keyboardFrame = [self.view convertRect:keyboardFrame fromView:nil];
    self.keyboardHeight = MAX(0.0, self.view.bounds.size.height - CGRectGetMinY(keyboardFrame));
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration animations:^{
        [self layoutComposePanelAnimated:NO];
    }];
}

- (void)keyboardWillHide:(NSNotification *)notification {
    if (!self.composing) return;
    self.keyboardHeight = 0;
}

- (void)layoutComposePanelAnimated:(BOOL)animated {
    if (!self.composing) return;
    self.composeOverlay.frame = self.view.bounds;
    CGFloat y = self.view.bounds.size.height - kJuboComposePanelHeight - self.keyboardHeight;
    CGRect target = CGRectMake(0, y, self.view.bounds.size.width, kJuboComposePanelHeight);
    if (animated) {
        [UIView animateWithDuration:0.25 animations:^{
            self.composePanel.frame = target;
        }];
    } else {
        self.composePanel.frame = target;
    }
}

#pragma mark - UITextViewDelegate

- (void)textViewDidChange:(UITextView *)textView {
    self.placeholderLabel.hidden = textView.text.length > 0;
}

#pragma mark - UIGestureRecognizerDelegate

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (gestureRecognizer.view == self.composeOverlay) {
        if (self.publishing) return NO; // 发布中禁止点空白处关闭
        if ([touch.view isDescendantOfView:self.composePanel]) {
            return NO;
        }
    }
    return YES;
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
    [sheet showInView:self.view];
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
    __weak ZCJuboViewController *weakSelf = self;
    [service deleteJuboWithID:postID completion:^(NSError *error) {
        ZCJuboViewController *strongSelf = weakSelf;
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
    [self.navigationController pushViewController:viewer animated:YES];
}

- (void)juboCellDidTapDelete:(UITableViewCell *)cell {
    NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
    if (!indexPath || (NSUInteger)indexPath.row >= self.posts.count) return;
    ZCJuboPost *post = [self.posts objectAtIndex:(NSUInteger)indexPath.row];
    [self deletePostWithID:post.postID];
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.posts.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ((NSUInteger)indexPath.row >= self.posts.count) return 60.0;
    ZCJuboPost *post = [self.posts objectAtIndex:(NSUInteger)indexPath.row];
    ZCJuboCellLayout layout = ZCJuboComputeLayout(post, tableView.bounds.size.width, post.mine);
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
}

@end
