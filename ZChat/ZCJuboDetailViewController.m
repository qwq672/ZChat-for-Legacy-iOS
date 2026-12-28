#import "ZCJuboDetailViewController.h"
#import "ZCJuboPost.h"
#import "ZCJuboShareViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCImageLoader.h"
#import "ZCImageViewerController.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kZCDetailInputBarHeight = 48.0;

static NSString *ZCJuboDetailFullTime(NSDate *date) {
    if (!date) return @"";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
    [formatter setDateFormat:@"yyyy-MM-dd HH:mm"];
    return [formatter stringFromDate:date] ?: @"";
}

static NSString *ZCJuboCommentTime(NSNumber *rawTimestamp) {
    NSTimeInterval ts = [rawTimestamp doubleValue];
    if (ts <= 0) return @"";
    return ZCJuboDetailFullTime([NSDate dateWithTimeIntervalSince1970:ts]);
}

static void ZCJuboFillThumb(UIView *container, UIImageView *imageView, NSString *content, CGFloat pixelSize) {
    UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:content maxPixelSize:pixelSize];
    if (cached) {
        imageView.image = cached;
        return;
    }
    ZCWeakReference *weakImageView = [ZCWeakReference referenceWithObject:imageView];
    [[ZCImageLoader sharedLoader] loadImageForContent:content maxPixelSize:pixelSize completion:^(UIImage *image) {
        UIImageView *strongView = [weakImageView object]; if (image && strongView) strongView.image = image;
    }];
}

@interface ZCJuboCommentCell : UITableViewCell
@property (nonatomic, strong) UIView *avatarView;
@property (nonatomic, strong) UILabel *initialLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *textLabelCustom;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIView *imageBox;
@property (nonatomic, strong) UIImageView *thumbImageView;
@property (nonatomic, copy) void (^onTapImage)(NSString *imageContent);
@end

@implementation ZCJuboCommentCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        _avatarView = [[UIView alloc] init];
        _avatarView.backgroundColor = ZCAvatarColorForName(@"评");
        _avatarView.layer.cornerRadius = ZCIsFlatStyle() ? 16.0 : 6.0;
        _avatarView.layer.masksToBounds = YES;
        [self.contentView addSubview:_avatarView];

        _initialLabel = [[UILabel alloc] initWithFrame:_avatarView.bounds];
        _initialLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _initialLabel.backgroundColor = [UIColor clearColor];
        _initialLabel.textColor = [UIColor whiteColor];
        _initialLabel.font = [UIFont boldSystemFontOfSize:14.0];
        _initialLabel.textAlignment = NSTextAlignmentCenter;
        [_avatarView addSubview:_initialLabel];

        _avatarImageView = [[UIImageView alloc] initWithFrame:_avatarView.bounds];
        _avatarImageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        [_avatarView addSubview:_avatarImageView];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.backgroundColor = [UIColor clearColor];
        _nameLabel.font = [UIFont boldSystemFontOfSize:13.0];
        [_nameLabel setTextColor:ZCPrimaryBlueColor()];
        [self.contentView addSubview:_nameLabel];

        _textLabelCustom = [[UILabel alloc] init];
        _textLabelCustom.backgroundColor = [UIColor clearColor];
        _textLabelCustom.font = [UIFont systemFontOfSize:14.0];
        _textLabelCustom.numberOfLines = 0;
        [self.contentView addSubview:_textLabelCustom];

        _timeLabel = [[UILabel alloc] init];
        _timeLabel.backgroundColor = [UIColor clearColor];
        _timeLabel.font = [UIFont systemFontOfSize:11.0];
        [_timeLabel setTextColor:ZCMutedTextColor()];
        [self.contentView addSubview:_timeLabel];

        _imageBox = [[UIView alloc] init];
        _imageBox.userInteractionEnabled = YES;
        [self.contentView addSubview:_imageBox];
        _thumbImageView = [[UIImageView alloc] initWithFrame:_imageBox.bounds];
        _thumbImageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _thumbImageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageBox.layer.cornerRadius = 4.0;
        _imageBox.layer.masksToBounds = YES;
        [_imageBox addSubview:_thumbImageView];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(imageTapped)];
        [_imageBox addGestureRecognizer:tap];
    }
    return self;
}

- (void)imageTapped {
    if (self.thumbImageView.image && self.onTapImage) {
        self.onTapImage(self.thumbImageView.accessibilityLabel ?: @"");
    }
}

+ (CGFloat)heightForComment:(NSDictionary *)comment width:(CGFloat)width {
    CGFloat textW = MAX(60.0, width - 52.0 - 12.0);
    NSString *text = ZCStringValue(comment[@"content"]);
    CGFloat y = 27.0;
    if (text.length > 0) {
        CGSize size = [text sizeWithFont:[UIFont systemFontOfSize:14.0]
                       constrainedToSize:CGSizeMake(textW, CGFLOAT_MAX)
                           lineBreakMode:NSLineBreakByWordWrapping];
        y += MAX(18.0, ceil(size.height)) + 4.0;
    }
    NSString *image = ZCStringValue(comment[@"image"]);
    if (image.length > 0) {
        y += 64.0 + 6.0;
    }
    y += 16.0;
    return MAX(54.0, y + 6.0);
}

- (void)configureWithComment:(NSDictionary *)comment {
    NSString *name = ZCStringValue(comment[@"name"]);
    self.nameLabel.text = name.length > 0 ? name : @"匿名";
    self.initialLabel.text = ZCInitialForName(self.nameLabel.text);
    self.avatarView.backgroundColor = ZCAvatarColorForName(self.nameLabel.text);
    self.avatarImageView.image = nil;
    NSString *avatar = ZCStringValue(comment[@"avatar"]);
    if (avatar.length > 0) {
        ZCWeakReference *weakAvatarView = [ZCWeakReference referenceWithObject:self.avatarImageView];
        [[ZCImageLoader sharedLoader] loadImageForContent:avatar maxPixelSize:64.0 completion:^(UIImage *image) {
            UIImageView *strongView = [weakAvatarView object]; if (image && strongView) strongView.image = image;
        }];
    }

    CGFloat width = self.contentView.bounds.size.width > 0 ? self.contentView.bounds.size.width : 320.0;
    CGFloat textW = MAX(60.0, width - 52.0 - 12.0);
    self.avatarView.frame = CGRectMake(12.0, 10.0, 32.0, 32.0);
    self.nameLabel.frame = CGRectMake(52.0, 7.0, textW, 18.0);

    NSString *text = ZCStringValue(comment[@"content"]);
    self.textLabelCustom.text = text;
    self.textLabelCustom.hidden = text.length == 0;
    CGFloat y = 27.0;
    if (text.length > 0) {
        CGSize size = [text sizeWithFont:self.textLabelCustom.font
                       constrainedToSize:CGSizeMake(textW, CGFLOAT_MAX)
                           lineBreakMode:NSLineBreakByWordWrapping];
        CGFloat h = MAX(18.0, ceil(size.height));
        self.textLabelCustom.frame = CGRectMake(52.0, y, textW, h);
        y += h + 4.0;
    } else {
        self.textLabelCustom.frame = CGRectZero;
    }

    NSString *image = ZCStringValue(comment[@"image"]);
    self.imageBox.hidden = image.length == 0;
    if (image.length > 0) {
        self.imageBox.frame = CGRectMake(52.0, y, 88.0, 64.0);
        self.thumbImageView.image = nil;
        self.thumbImageView.accessibilityLabel = image;
        ZCJuboFillThumb(self.imageBox, self.thumbImageView, image, 176.0);
        y += 64.0 + 6.0;
    } else {
        self.imageBox.frame = CGRectZero;
        self.thumbImageView.accessibilityLabel = nil;
    }
    self.timeLabel.text = ZCJuboCommentTime(comment[@"created_at"]);
    self.timeLabel.frame = CGRectMake(52.0, y - 2.0, textW, 14.0);
    self.avatarView.layer.cornerRadius = ZCIsFlatStyle() ? 16.0 : 6.0;
    self.nameLabel.textColor = ZCIsFlatStyle() ? (ZCIsDarkModeEnabled() ? ZCColorFromHex(0x7FA8F0) : ZCColorFromHex(0x576B95)) : ZCPrimaryBlueColor();
    self.textLabelCustom.textColor = ZCTextColor();
    self.timeLabel.textColor = ZCMutedTextColor();
    self.backgroundColor = ZCSurfaceColor();
    self.selectionStyle = UITableViewCellSelectionStyleNone;
}

@end

@interface ZCJuboDetailViewController () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate, UIActionSheetDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, copy) NSString *postID;
@property (nonatomic, strong) ZCJuboPost *post;
@property (nonatomic, strong) NSMutableArray *comments;
@property (nonatomic, assign) BOOL liking;
@property (nonatomic, assign) BOOL sendingComment;
@property (nonatomic, assign) BOOL commentImageUploading;
@property (nonatomic, copy) NSString *commentImageURL;
@property (nonatomic, assign) CGFloat keyboardHeight;
@property (nonatomic, assign) CGFloat lastHeaderWidth;
@property (nonatomic, strong) UIView *commentImageStrip;
@property (nonatomic, strong) UIImageView *commentImageThumb;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIView *inputBar;
@property (nonatomic, strong) UIImageView *inputBarBgView;
@property (nonatomic, strong) UIImageView *commentFieldBgView;
@property (nonatomic, strong) UIView *inputBarTopLine;
@property (nonatomic, strong) UITextField *commentField;
@property (nonatomic, strong) UIButton *imageButton;
@property (nonatomic, strong) UIButton *sendButton;
@property (nonatomic, strong) UIButton *likeButton;
@property (nonatomic, assign) BOOL pendingCommentPickerIsCamera;
@end

@implementation ZCJuboDetailViewController

- (instancetype)initWithPostID:(NSString *)postID {
    self = [super init];
    if (self) {
        _postID = [postID copy];
        _comments = [NSMutableArray array];
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (instancetype)initWithPost:(ZCJuboPost *)post {
    self = [self initWithPostID:post.postID];
    if (self) {
        _post = post;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"巨博详情";
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    if ([self.tableView respondsToSelector:@selector(setKeyboardDismissMode:)]) {
        self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    }
    if ([self.tableView respondsToSelector:@selector(setSeparatorInset:)]) {
        self.tableView.separatorInset = UIEdgeInsetsMake(0.0, 64.0, 0.0, 0.0);
    }
    [self.view addSubview:self.tableView];

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(0.0, 0.0, self.view.bounds.size.width, 52.0)];
    self.emptyLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.font = [UIFont systemFontOfSize:13.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.text = @"正在加载评论…";
    self.tableView.tableFooterView = self.emptyLabel;

    self.inputBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.inputBar.backgroundColor = ZCSurfaceColor();
    self.inputBarBgView = [[UIImageView alloc] initWithFrame:self.inputBar.bounds];
    self.inputBarBgView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.inputBar addSubview:self.inputBarBgView];
    self.inputBarTopLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, self.inputBar.bounds.size.width, 0.5)];
    self.inputBarTopLine.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.inputBarTopLine.backgroundColor = ZCSeparatorColor();
    [self.inputBar addSubview:self.inputBarTopLine];
    self.commentFieldBgView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.commentFieldBgView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.inputBar addSubview:self.commentFieldBgView];
    self.commentImageStrip = [[UIView alloc] initWithFrame:CGRectZero];
    self.commentImageStrip.backgroundColor = ZCSurfaceColor();
    self.commentImageStrip.hidden = YES;
    self.commentImageThumb = [[UIImageView alloc] initWithFrame:CGRectMake(10.0, 5.0, 42.0, 42.0)];
    self.commentImageThumb.contentMode = UIViewContentModeScaleAspectFill;
    self.commentImageThumb.clipsToBounds = YES;
    self.commentImageThumb.layer.cornerRadius = 4.0;
    [self.commentImageStrip addSubview:self.commentImageThumb];
    UILabel *tip = [[UILabel alloc] initWithFrame:CGRectMake(62.0, 0.0, 240.0, 52.0)];
    tip.backgroundColor = [UIColor clearColor];
    tip.textColor = ZCMutedTextColor();
    tip.font = [UIFont systemFontOfSize:12.0];
    tip.text = @"已添加图片（点下方「已选图」可移除）";
    [self.commentImageStrip addSubview:tip];
    [self.view addSubview:self.commentImageStrip];
    [self.view addSubview:self.inputBar];

    self.imageButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    [self.imageButton setTitle:@"图片" forState:UIControlStateNormal];
    [self.imageButton addTarget:self action:@selector(imageButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.inputBar addSubview:self.imageButton];

    self.sendButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    [self.sendButton setTitle:@"发送" forState:UIControlStateNormal];
    [self.sendButton addTarget:self action:@selector(sendCommentTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.inputBar addSubview:self.sendButton];

    self.commentField = [[UITextField alloc] initWithFrame:CGRectZero];
    self.commentField.borderStyle = UITextBorderStyleNone;
    self.commentField.font = [UIFont systemFontOfSize:14.0];
    self.commentField.placeholder = @"写下你的评论…";
    UIView *fieldPad = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 10.0, 1.0)];
    self.commentField.leftView = fieldPad;
    self.commentField.leftViewMode = UITextFieldViewModeAlways;
    self.commentField.returnKeyType = UIReturnKeySend;
    self.commentField.delegate = self;
    [self.inputBar addSubview:self.commentField];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillShow:) name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillHide:) name:UIKeyboardWillHideNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillShow:) name:ZCKeyboardWillChangeFrameNotificationName object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme) name:ZCThemeDidChangeNotification object:nil];

    [self applyTheme];
    [self reloadHeaderView];
    [self loadDetail];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width;
    if (width > 0 && fabs(width - self.lastHeaderWidth) > 1.0) {
        self.lastHeaderWidth = width;
        [self reloadHeaderView];
    }
    [self layoutFramesWithKeyboardHeight:self.keyboardHeight];
}

- (void)updateCommentImageStrip {
    BOOL show = self.commentImageURL.length > 0;
    self.commentImageStrip.hidden = !show;
    self.commentImageThumb.image = nil;
    if (show) {
        ZCWeakReference *weakThumb = [ZCWeakReference referenceWithObject:self.commentImageThumb];
        [[ZCImageLoader sharedLoader] loadImageForContent:self.commentImageURL maxPixelSize:84.0 completion:^(UIImage *image) {
            UIImageView *strongThumb = [weakThumb object];
            if (image && strongThumb) strongThumb.image = image;
        }];
    }
    [self layoutFramesWithKeyboardHeight:self.keyboardHeight];
}

- (void)layoutFramesWithKeyboardHeight:(CGFloat)keyboardHeight {
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    if (width <= 0 || height <= 0) return;
    CGFloat inputY = height - keyboardHeight - kZCDetailInputBarHeight;
    CGFloat stripH = self.commentImageURL.length > 0 ? 52.0 : 0.0;
    self.inputBar.frame = CGRectMake(0.0, inputY, width, kZCDetailInputBarHeight);
    self.commentImageStrip.frame = CGRectMake(0.0, inputY - stripH, width, stripH);
    self.tableView.frame = CGRectMake(0.0, 0.0, width, MAX(40.0, inputY - stripH));
    self.emptyLabel.frame = CGRectMake(16.0, 0.0, width - 32.0, 52.0);

    CGFloat pad = 8.0;
    self.imageButton.frame = CGRectMake(pad, 8.0, 50.0, 32.0);
    self.sendButton.frame = CGRectMake(width - pad - 58.0, 8.0, 58.0, 32.0);
    self.commentField.frame = CGRectMake(pad + 56.0, 8.0, MAX(40.0, width - 2.0 * pad - 120.0), 32.0);
}

- (void)applyTheme {
    BOOL flat = ZCIsFlatStyle();
    BOOL dark = ZCIsDarkModeEnabled();
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.backgroundColor = flat ? ZCSurfaceColor() : ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.inputBarTopLine.backgroundColor = ZCSeparatorColor();
    if (flat) {
        self.inputBar.backgroundColor = ZCSurfaceColor();
        self.inputBarBgView.hidden = YES;
        self.inputBarTopLine.hidden = NO;
        self.commentFieldBgView.hidden = YES;
        self.commentField.borderStyle = UITextBorderStyleNone;
        self.commentField.backgroundColor = ZCColorFromHex(dark ? 0x2C2C2E : 0xF1F2F6);
        self.commentField.layer.cornerRadius = 6.0;
        self.commentField.layer.masksToBounds = YES;
        self.commentField.textColor = ZCTextColor();

        [self.imageButton setBackgroundImage:nil forState:UIControlStateNormal];
        self.imageButton.backgroundColor = [UIColor clearColor];
        self.imageButton.layer.borderWidth = 0.0;
        [self.imageButton setTitleColor:ZCPrimaryBlueColor() forState:UIControlStateNormal];
        self.imageButton.titleLabel.font = [UIFont systemFontOfSize:14.0];
        self.imageButton.titleLabel.shadowColor = nil;

        [self.sendButton setBackgroundImage:nil forState:UIControlStateNormal];
        self.sendButton.backgroundColor = ZCPrimaryBlueColor();
        self.sendButton.layer.borderWidth = 0.0;
        self.sendButton.layer.cornerRadius = 6.0;
        self.sendButton.layer.masksToBounds = YES;
        [self.sendButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        self.sendButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
        self.sendButton.titleLabel.shadowColor = nil;
    } else {
        self.inputBar.backgroundColor = [UIColor clearColor];
        self.inputBarBgView.hidden = NO;
        self.inputBarBgView.image = ZCInputBarBackgroundImage();
        self.inputBarTopLine.hidden = YES;
        self.commentFieldBgView.hidden = NO;
        self.commentFieldBgView.image = ZCInsetFieldBackgroundImageForCapsule(YES);
        self.commentField.borderStyle = UITextBorderStyleNone;
        self.commentField.backgroundColor = [UIColor clearColor];
        self.commentField.layer.cornerRadius = 0.0;
        self.commentField.layer.masksToBounds = NO;
        self.commentField.textColor = ZCTextColor();
        ZCStyleSkeuoButton(self.imageButton, dark ? 0x4A4A52 : 0xF4F5F8, NO);
        ZCStyleSkeuoButton(self.sendButton, 0x2E7CF6, YES);
        self.sendButton.layer.cornerRadius = 6.0;
    }
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self reloadHeaderView];
    [self.tableView reloadData];
}

#pragma mark - Data

- (void)loadDetail {
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service || self.postID.length == 0) {
        self.emptyLabel.text = @"无法获取动态信息";
        return;
    }
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service fetchJuboDetailWithID:self.postID completion:^(ZCJuboPost *post, NSArray *comments, NSError *error) {
        ZCJuboDetailViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        if (error || !post) {
            if (!strongSelf.post) {
                strongSelf.emptyLabel.text = error.localizedDescription ?: @"这条巨博不存在或已删除";
            } else {
                strongSelf.emptyLabel.text = @"评论加载失败，点下方发送框仍可评论";
            }
            return;
        }
        if (strongSelf.liking && strongSelf.post) {
            post.liked = strongSelf.post.liked;
            post.likes = strongSelf.post.likes;
        }
        strongSelf.post = post;
        strongSelf.comments = [comments mutableCopy] ?: [NSMutableArray array];
        if (post.commentsCount < (NSInteger)strongSelf.comments.count) {
            post.commentsCount = (NSInteger)strongSelf.comments.count;
        }
        strongSelf.emptyLabel.hidden = strongSelf.comments.count > 0;
        if (strongSelf.emptyLabel.hidden == NO) strongSelf.emptyLabel.text = @"还没有评论，来抢沙发吧";
        [strongSelf reloadHeaderView];
        [strongSelf.tableView reloadData];
        if (strongSelf.onPostUpdated) strongSelf.onPostUpdated(post);
    }];
}

- (void)reloadHeaderView {
    CGFloat width = self.tableView.bounds.size.width > 0 ? self.tableView.bounds.size.width : 320.0;
    if (!self.post) {
        self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 4.0)];
        return;
    }
    ZCJuboPost *post = self.post;
    UIView *header = [[UIView alloc] initWithFrame:CGRectZero];
    header.backgroundColor = ZCSurfaceColor();

    UIView *avatarContainer = [[UIView alloc] initWithFrame:CGRectMake(12.0, 12.0, 44.0, 44.0)];
    avatarContainer.backgroundColor = ZCAvatarColorForName(post.name);
    avatarContainer.layer.cornerRadius = ZCIsFlatStyle() ? 22.0 : 9.0;
    avatarContainer.layer.masksToBounds = YES;
    [header addSubview:avatarContainer];
    UILabel *initial = [[UILabel alloc] initWithFrame:avatarContainer.bounds];
    initial.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    initial.backgroundColor = [UIColor clearColor];
    initial.textColor = [UIColor whiteColor];
    initial.font = [UIFont boldSystemFontOfSize:18.0];
    initial.textAlignment = NSTextAlignmentCenter;
    initial.text = ZCInitialForName(post.name);
    [avatarContainer addSubview:initial];
    UIImageView *avatarImageView = [[UIImageView alloc] initWithFrame:avatarContainer.bounds];
    avatarImageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
    [avatarContainer addSubview:avatarImageView];
    if (post.avatar.length > 0) {
        ZCWeakReference *weakAvatar = [ZCWeakReference referenceWithObject:avatarImageView];
        [[ZCImageLoader sharedLoader] loadImageForContent:post.avatar maxPixelSize:88.0 completion:^(UIImage *image) {
            UIImageView *strongView = [weakAvatar object]; if (image && strongView) strongView.image = image;
        }];
    }

    CGFloat textX = 66.0;
    CGFloat textW = MAX(60.0, width - textX - 12.0);
    UILabel *nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(textX, 13.0, textW, 20.0)];
    nameLabel.backgroundColor = [UIColor clearColor];
    nameLabel.font = [UIFont boldSystemFontOfSize:15.0];
    nameLabel.textColor = ZCIsFlatStyle() ? (ZCIsDarkModeEnabled() ? ZCColorFromHex(0x7FA8F0) : ZCColorFromHex(0x576B95)) : ZCTextColor();
    nameLabel.text = post.name.length > 0 ? post.name : @"匿名";
    [header addSubview:nameLabel];

    UILabel *timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(textX, 35.0, textW, 15.0)];
    timeLabel.backgroundColor = [UIColor clearColor];
    timeLabel.font = [UIFont systemFontOfSize:11.0];
    timeLabel.textColor = ZCMutedTextColor();
    timeLabel.text = ZCJuboDetailFullTime(post.createdAt);
    [header addSubview:timeLabel];

    CGFloat y = 68.0;
    if (post.content.length > 0) {
        UIFont *font = [UIFont systemFontOfSize:ZCIsFlatStyle() ? 16.0 : 15.0];
        CGFloat contentW = MAX(40.0, width - 24.0);
        CGSize size = [post.content sizeWithFont:font
                               constrainedToSize:CGSizeMake(contentW, CGFLOAT_MAX)
                                   lineBreakMode:NSLineBreakByWordWrapping];
        CGFloat h = MAX(20.0, ceil(size.height));
        UILabel *contentLabel = [[UILabel alloc] initWithFrame:CGRectMake(12.0, y, contentW, h)];
        contentLabel.backgroundColor = [UIColor clearColor];
        contentLabel.font = font;
        contentLabel.textColor = ZCTextColor();
        contentLabel.numberOfLines = 0;
        contentLabel.lineBreakMode = NSLineBreakByWordWrapping;
        contentLabel.text = post.content;
        [header addSubview:contentLabel];
        y += h + 10.0;
    }

    NSUInteger imageCount = post.images.count;
    if (imageCount > 0) {
        NSUInteger columns = imageCount == 1 ? 1 : 3;
        CGFloat gap = 6.0;
        CGFloat side = imageCount == 1 ? MIN(190.0, width - 24.0) : floor((width - 24.0 - 2.0 * gap) / 3.0);
        NSUInteger rows = (imageCount + columns - 1) / columns;
        for (NSUInteger i = 0; i < imageCount; i++) {
            NSUInteger row = i / columns;
            NSUInteger col = i % columns;
            CGRect frame = CGRectMake(12.0 + col * (side + gap), y + row * (side + gap), side, side);
            UIView *box = [[UIView alloc] initWithFrame:frame];
            box.backgroundColor = ZCSeparatorColor();
            box.layer.cornerRadius = 4.0;
            box.layer.masksToBounds = YES;
            box.userInteractionEnabled = YES;
            box.tag = (NSInteger)i;
            [header addSubview:box];
            UIImageView *iv = [[UIImageView alloc] initWithFrame:box.bounds];
            iv.contentMode = UIViewContentModeScaleAspectFill;
            iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [box addSubview:iv];
            ZCJuboFillThumb(box, iv, [post.images objectAtIndex:i], side * 2.0);
            UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(detailImageTapped:)];
            [box addGestureRecognizer:tap];
        }
        y += rows * side + (rows - 1) * gap + 12.0;
    }

    UIView *sepLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, y, width, 0.5)];
    sepLine.backgroundColor = ZCSeparatorColor();
    [header addSubview:sepLine];

    CGFloat rowX = 12.0;
    CGFloat rowW = MIN(width - 24.0, 640.0);
    CGFloat shareW = 64.0;
    CGFloat delW = post.mine ? 56.0 : 0.0;
    CGFloat btnCount = post.mine ? 4.0 : 3.0;
    CGFloat gaps = (btnCount - 1.0) * 8.0;
    CGFloat flexW = floor((rowW - shareW - delW - gaps) / 2.0);
    CGFloat by = y + 10.0;
    CGFloat cx = rowX;

    self.likeButton = [self styledHeaderButtonWithTitle:@""];
    self.likeButton.frame = CGRectMake(cx, by, flexW, 30.0);
    cx += flexW + 8.0;
    [self.likeButton addTarget:self action:@selector(likeTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:self.likeButton];

    UIButton *commentButton = [self styledHeaderButtonWithTitle:@""];
    NSInteger cmCount = MAX(post.commentsCount, (NSInteger)self.comments.count);
    [commentButton setTitle:(cmCount > 0 ? [NSString stringWithFormat:@"评论 %ld", (long)cmCount] : @"评论") forState:UIControlStateNormal];
    commentButton.frame = CGRectMake(cx, by, flexW, 30.0);
    cx += flexW + 8.0;
    [commentButton addTarget:self action:@selector(focusCommentField) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:commentButton];

    UIButton *shareButton = [self styledHeaderButtonWithTitle:@"转发"];
    shareButton.frame = CGRectMake(cx, by, shareW, 30.0);
    cx += shareW + (post.mine ? 8.0 : 0.0);
    [shareButton addTarget:self action:@selector(shareTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:shareButton];

    if (post.mine) {
        UIButton *deleteButton = [self styledHeaderButtonWithTitle:@"删除"];
        deleteButton.frame = CGRectMake(cx, by, delW, 30.0);
        if (ZCIsFlatStyle()) {
            [deleteButton setTitleColor:ZCWarningRedColor() forState:UIControlStateNormal];
        }
        [deleteButton addTarget:self action:@selector(deleteTapped) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:deleteButton];
    }

    [self refreshLikeButton];
    y = by + 30.0 + 12.0;
    if (!ZCIsFlatStyle()) {
        UIView *bottomBevel = [[UIView alloc] initWithFrame:CGRectMake(0.0, y - 1.0, width, 1.0)];
        bottomBevel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.08];
        [header addSubview:bottomBevel];
    }
    header.frame = CGRectMake(0.0, 0.0, width, y);
    self.tableView.tableHeaderView = header;
}

- (UIButton *)styledHeaderButtonWithTitle:(NSString *)title {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    if (ZCIsFlatStyle()) {
        button.backgroundColor = ZCIsDarkModeEnabled() ? ZCColorFromHex(0x35353A) : ZCColorFromHex(0xF2F4F8);
        button.layer.cornerRadius = 6.0;
        button.layer.masksToBounds = YES;
        button.layer.borderWidth = 0.0;
        button.titleLabel.font = [UIFont systemFontOfSize:13.0];
        [button setTitleColor:(ZCIsDarkModeEnabled() ? ZCColorFromHex(0x7FA8F0) : ZCColorFromHex(0x576B95)) forState:UIControlStateNormal];
    } else {
        ZCStyleSkeuoButton(button, ZCIsDarkModeEnabled() ? 0x4A4A52 : 0xF4F5F8, NO);
    }
    [button setTitle:title forState:UIControlStateNormal];
    return button;
}

- (void)refreshLikeButton {
    if (!self.likeButton || !self.post) return;
    BOOL liked = self.post.liked;
    NSInteger likes = self.post.likes;
    NSString *title = liked ? (likes > 0 ? [NSString stringWithFormat:@"已赞 (%ld)", (long)likes] : @"已赞")
                            : (likes > 0 ? [NSString stringWithFormat:@"赞 (%ld)", (long)likes] : @"赞");
    [self.likeButton setTitle:title forState:UIControlStateNormal];
    if (ZCIsFlatStyle()) {
        BOOL dark = ZCIsDarkModeEnabled();
        self.likeButton.backgroundColor = liked ? [ZCWarningRedColor() colorWithAlphaComponent:0.12] :
            ZCColorFromHex(dark ? 0x35353A : 0xF2F4F8);
        [self.likeButton setTitleColor:(liked ? ZCWarningRedColor() : (dark ? ZCColorFromHex(0x7FA8F0) : ZCColorFromHex(0x576B95))) forState:UIControlStateNormal];
        self.likeButton.titleLabel.font = [UIFont systemFontOfSize:13.0];
    } else {
        ZCStyleSkeuoButton(self.likeButton, liked ? 0x2E7CF6 : (ZCIsDarkModeEnabled() ? 0x4A4A52 : 0xF4F5F8), liked);
    }
}

- (void)detailImageTapped:(UITapGestureRecognizer *)gesture {
    NSInteger index = gesture.view.tag;
    if (index < 0 || (NSUInteger)index >= self.post.images.count) return;
    NSString *url = [self.post.images objectAtIndex:(NSUInteger)index];
    ZCImageViewerController *viewer = [[ZCImageViewerController alloc] initWithContent:url title:@"图片"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:viewer];
    ZCApplyNavigationBarAppearance(nav.navigationBar);
    ZCPresentModalController(self, nav, YES);
}

#pragma mark - Actions

- (void)likeTapped {
    if (self.liking || !self.post) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    self.liking = YES;
    BOOL wasLiked = self.post.liked;
    NSInteger wasLikes = self.post.likes;
    self.post.liked = !wasLiked;
    self.post.likes = MAX(0, wasLikes + (wasLiked ? -1 : 1));
    [self refreshLikeButton];

    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service likeJuboWithID:self.post.postID completion:^(BOOL liked, NSInteger likes, NSError *error) {
        ZCJuboDetailViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        strongSelf.liking = NO;
        if (error) {
            strongSelf.post.liked = wasLiked;
            strongSelf.post.likes = wasLikes;
            [strongSelf refreshLikeButton];
            [ZCHUD showToastWithText:error.localizedDescription ?: @"操作失败"];
            return;
        }
        strongSelf.post.liked = liked;
        strongSelf.post.likes = likes;
        [strongSelf refreshLikeButton];
        if (strongSelf.onPostUpdated) strongSelf.onPostUpdated(strongSelf.post);
    }];
}

- (void)focusCommentField {
    [self.commentField becomeFirstResponder];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self sendCommentTapped];
    return YES;
}

- (void)sendCommentTapped {
    if (self.sendingComment) return;
    if (self.commentImageUploading) {
        [ZCHUD showToastWithText:@"图片上传中，请稍候"];
        return;
    }
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    NSString *text = [self.commentField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *image = self.commentImageURL ?: @"";
    if (text.length == 0 && image.length == 0) {
        [ZCHUD showToastWithText:@"写点什么再评论"];
        return;
    }
    self.sendingComment = YES;
    self.sendButton.enabled = NO;
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service commentJuboWithID:self.postID content:text image:image completion:^(NSDictionary *comment, NSError *error) {
        ZCJuboDetailViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        strongSelf.sendingComment = NO;
        strongSelf.sendButton.enabled = YES;
        if (error) {
            ZCShowAlert(@"评论失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        if (comment) [strongSelf.comments addObject:comment];
        if (strongSelf.post) strongSelf.post.commentsCount = MAX(strongSelf.post.commentsCount + 1, (NSInteger)strongSelf.comments.count);
        strongSelf.commentField.text = @"";
        strongSelf.commentImageURL = nil;
        [strongSelf.imageButton setTitle:@"图片" forState:UIControlStateNormal];
        [strongSelf updateCommentImageStrip];
        [strongSelf.commentField resignFirstResponder];
        strongSelf.emptyLabel.hidden = strongSelf.comments.count > 0;
        [strongSelf reloadHeaderView];
        [strongSelf.tableView reloadData];
        if (strongSelf.comments.count > 0) {
            NSIndexPath *last = [NSIndexPath indexPathForRow:(NSInteger)strongSelf.comments.count - 1 inSection:0];
            [strongSelf.tableView scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:YES];
        }
        if (strongSelf.post && strongSelf.onPostUpdated) strongSelf.onPostUpdated(strongSelf.post);
    }];
}

- (void)shareTapped {
    if (!self.post) return;
    ZCJuboShareViewController *share = [[ZCJuboShareViewController alloc] initWithPost:self.post];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:share];
    ZCApplyNavigationBarAppearance(nav.navigationBar);
    ZCPresentModalController(self, nav, YES);
}

- (void)deleteTapped {
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"删除这条动态？" delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:@"删除" otherButtonTitles:nil];
    sheet.tag = 903;
    ZCShowActionSheet(sheet, self.view);
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == actionSheet.cancelButtonIndex || buttonIndex < 0) return;
    if (actionSheet.tag == 901) {
        if (buttonIndex == 0) {
            UIActionSheet *pick = [[UIActionSheet alloc] initWithTitle:@"添加评论图片" delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil otherButtonTitles:@"拍照", @"从相册选择", nil];
            if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
                pick = [[UIActionSheet alloc] initWithTitle:@"添加评论图片" delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil otherButtonTitles:@"从相册选择", nil];
            }
            pick.tag = 902;
            ZCShowActionSheet(pick, self.view);
        } else if (buttonIndex == 1) {
            self.commentImageURL = nil;
            [self.imageButton setTitle:@"图片" forState:UIControlStateNormal];
            [self updateCommentImageStrip];
        }
        return;
    }
    if (actionSheet.tag == 902) {
        BOOL hasCamera = [UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera];
        if (hasCamera && buttonIndex == 0) {
            [self presentCommentPicker:YES];
        } else if (buttonIndex == (hasCamera ? 1 : 0)) {
            [self presentCommentPicker:NO];
        }
        return;
    }
    if (actionSheet.tag == 903 && buttonIndex == actionSheet.destructiveButtonIndex) {
        id<ZCChatService> service = [ZCChatClient sharedClient].service;
        if (!service || self.postID.length == 0) return;
        [ZCHUD showWithText:@"删除中…"];
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        [service deleteJuboWithID:self.postID completion:^(NSError *error) {
            ZCJuboDetailViewController *strongSelf = [weakSelf object];
            if (!strongSelf) return;
            if (error) {
                [ZCHUD hide];
                ZCShowAlert(@"删除失败", error.localizedDescription ?: @"请稍后重试");
                return;
            }
            [ZCHUD showToastWithText:@"已删除"];
            if (strongSelf.onPostDeleted) strongSelf.onPostDeleted(strongSelf.postID);
            [strongSelf.navigationController popViewControllerAnimated:YES];
        }];
    }
}

#pragma mark - Comment image

- (void)imageButtonTapped {
    [self.commentField resignFirstResponder];
    UIActionSheet *sheet = nil;
    if (self.commentImageURL.length > 0) {
        sheet = [[UIActionSheet alloc] initWithTitle:@"评论图片" delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil otherButtonTitles:@"重新选择图片", @"移除已选图片", nil];
        sheet.tag = 901;
    } else {
        BOOL camera = [UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera];
        sheet = camera ? [[UIActionSheet alloc] initWithTitle:@"添加评论图片" delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil otherButtonTitles:@"拍照", @"从相册选择", nil]
                       : [[UIActionSheet alloc] initWithTitle:@"添加评论图片" delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil otherButtonTitles:@"从相册选择", nil];
        sheet.tag = 902;
    }
    ZCShowActionSheet(sheet, self.view);
}

- (void)presentCommentPicker:(BOOL)isCamera {
    if (![UIImagePickerController isSourceTypeAvailable:isCamera ? UIImagePickerControllerSourceTypeCamera : UIImagePickerControllerSourceTypePhotoLibrary]) {
        ZCShowAlert(@"无法打开", @"当前设备不支持此图片来源");
        return;
    }
    self.pendingCommentPickerIsCamera = isCamera;
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = isCamera ? UIImagePickerControllerSourceTypeCamera : UIImagePickerControllerSourceTypePhotoLibrary;
    picker.delegate = self;
    picker.allowsEditing = NO;
    ZCPresentModalController(self, picker, YES);
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *image = [info objectForKey:UIImagePickerControllerEditedImage] ?: [info objectForKey:UIImagePickerControllerOriginalImage];
    ZCDismissModalController(picker, YES, nil);
    if (!image) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    self.commentImageUploading = YES;
    self.commentImageURL = nil;
    [self updateCommentImageStrip];
    [self.imageButton setTitle:@"上传中" forState:UIControlStateNormal];
    [ZCHUD showWithText:@"上传图片…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSData *jpeg = [ZCImageLoader jpegDataForImage:image maxPixelSize:1280.0 quality:0.78];
            dispatch_async(dispatch_get_main_queue(), ^{
                ZCJuboDetailViewController *strongSelf = [weakSelf object];
                if (!strongSelf) return;
                if (jpeg.length == 0) {
                    strongSelf.commentImageUploading = NO;
                    [ZCHUD hide];
                    [strongSelf.imageButton setTitle:@"图片" forState:UIControlStateNormal];
                    ZCShowAlert(@"上传失败", @"无法读取图片");
                    return;
                }
                [service uploadJuboImageData:jpeg completion:^(NSString *imageURL, NSError *error) {
                    ZCJuboDetailViewController *innerSelf = [weakSelf object];
                    if (!innerSelf) return;
                    innerSelf.commentImageUploading = NO;
                    [ZCHUD hide];
                    if (error || imageURL.length == 0) {
                        [innerSelf.imageButton setTitle:@"图片" forState:UIControlStateNormal];
                        ZCShowAlert(@"上传失败", error.localizedDescription ?: @"图片上传失败");
                        return;
                    }
                    innerSelf.commentImageURL = imageURL;
                    [innerSelf.imageButton setTitle:@"已选图" forState:UIControlStateNormal];
                    [innerSelf updateCommentImageStrip];
                }];
            });
        }
    });
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    ZCDismissModalController(picker, YES, nil);
}

#pragma mark - Keyboard

- (void)keyboardWillShow:(NSNotification *)notification {
    NSValue *frameValue = notification.userInfo[UIKeyboardFrameEndUserInfoKey];
    CGRect keyboardFrame = CGRectZero;
    if ([frameValue isKindOfClass:[NSValue class]]) {
        [frameValue getValue:&keyboardFrame];
    }
    CGRect frame = [self.view convertRect:keyboardFrame fromView:nil];
    CGFloat overlap = MAX(0.0, CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(frame));
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    self.keyboardHeight = overlap;
    [UIView animateWithDuration:MAX(0.05, duration) animations:^{
        [self layoutFramesWithKeyboardHeight:overlap];
        [self.tableView layoutIfNeeded];
    }];
}

- (void)keyboardWillHide:(NSNotification *)notification {
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    self.keyboardHeight = 0.0;
    [UIView animateWithDuration:MAX(0.05, duration) animations:^{
        [self layoutFramesWithKeyboardHeight:0.0];
        [self.tableView layoutIfNeeded];
    }];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.comments.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ((NSUInteger)indexPath.row >= self.comments.count) return 50.0;
    id comment = [self.comments objectAtIndex:(NSUInteger)indexPath.row];
    if (![comment isKindOfClass:[NSDictionary class]]) return 50.0;
    CGFloat width = tableView.bounds.size.width > 0 ? tableView.bounds.size.width : 320.0;
    return [ZCJuboCommentCell heightForComment:comment width:width];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"ZCJuboCommentCell";
    ZCJuboCommentCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) cell = [[ZCJuboCommentCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    if ((NSUInteger)indexPath.row < self.comments.count) {
        id comment = [self.comments objectAtIndex:(NSUInteger)indexPath.row];
        if ([comment isKindOfClass:[NSDictionary class]]) [cell configureWithComment:comment];
    }
    if (!ZCIsFlatStyle()) ZCApplySkeuoCellAppearance(cell);
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    cell.onTapImage = ^(NSString *url) {
        if (url.length == 0) return;
        ZCJuboDetailViewController *strongSelf = [weakSelf object];
        ZCImageViewerController *viewer = [[ZCImageViewerController alloc] initWithContent:url title:@"评论图片"];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:viewer];
        ZCApplyNavigationBarAppearance(nav.navigationBar);
        ZCPresentModalController(strongSelf, nav, YES);
    };
    return cell;
}

@end
