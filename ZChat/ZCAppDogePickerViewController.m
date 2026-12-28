#import "ZCAppDogePickerViewController.h"
#import "ZCChatClient.h"
#import "ZCImageLoader.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCWeakReference.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kZCAppPickerRowHeight = 98.0;
static const CGFloat kZCAppPickerCardHeight = 90.0;
static const CGFloat kZCAppPickerSearchHeaderHeight = 52.0;
static const CGFloat kZCAppPickerInfoBarHeight = 30.0;
static const CGFloat kZCAppPickerBottomBarHeight = 82.0;

static NSString *ZCAppDogeDownloadsText(NSInteger downloads) {
    if (downloads < 0) downloads = 0;
    if (downloads >= 10000) {
        NSString *value = [NSString stringWithFormat:@"%.1f", (double)downloads / 10000.0];
        if ([value hasSuffix:@".0"]) {
            value = [value substringToIndex:value.length - 2];
        }
        return [value stringByAppendingString:@"万次下载"];
    }
    return [NSString stringWithFormat:@"%ld 次下载", (long)downloads];
}

// version 可能为 "1.1.0 · iOS5"，拆出纯版本号与系统兼容标签。
static void ZCAppDogeParseVersion(NSDictionary *app, NSString **versionOut, NSString **compatOut) {
    NSString *raw = [ZCStringValue(app[@"version"]) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSArray *parts = [raw componentsSeparatedByString:@"·"];
    NSString *ver = parts.count > 0 ? [[parts objectAtIndex:0] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
    NSString *compat = @"";
    if (parts.count > 1) {
        NSMutableArray *extra = [NSMutableArray array];
        for (NSUInteger i = 1; i < parts.count; i++) {
            NSString *piece = [[parts objectAtIndex:i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (piece.length > 0) [extra addObject:piece];
        }
        compat = [extra componentsJoinedByString:@" · "];
    }
    if (compat.length > 16) compat = [compat substringToIndex:16];
    NSString *versionText = ver.length > 0 ? (([ver hasPrefix:@"v"] || [ver hasPrefix:@"V"]) ? ver : [@"v" stringByAppendingString:ver]) : @"";
    if (versionOut) *versionOut = versionText;
    if (compatOut) *compatOut = compat;
}

static NSString *ZCAppDogeUpdateShortText(NSDictionary *app) {
    NSString *updated = ZCStringValue(app[@"updated_at"]);
    if (updated.length >= 10) {
        return [NSString stringWithFormat:@"更新于 %@", [updated substringWithRange:NSMakeRange(5, 5)]];
    }
    return @"";
}

@interface ZCAppDogeAppCell : UITableViewCell
@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) UILabel *iconLabel;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *topBadgeLabel;
@property (nonatomic, strong) UILabel *compatBadgeLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UILabel *updateLabel;
@property (nonatomic, strong) UILabel *downloadsLabel;
@property (nonatomic, strong) UILabel *checkLabel;
@property (nonatomic, copy) NSString *iconURL;
@property (nonatomic, assign, readwrite) BOOL cardSelected;
- (void)configureWithApp:(NSDictionary *)app selected:(BOOL)selected;
- (void)setCardSelected:(BOOL)selected;
@end

@implementation ZCAppDogeAppCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];

        _cardView = [[UIView alloc] initWithFrame:CGRectZero];
        _cardView.backgroundColor = ZCSurfaceColor();
        _cardView.layer.cornerRadius = 11.0;
        _cardView.layer.masksToBounds = NO;
        [self.contentView addSubview:_cardView];

        _iconLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _iconLabel.textColor = [UIColor whiteColor];
        _iconLabel.font = [UIFont boldSystemFontOfSize:23.0];
        _iconLabel.textAlignment = NSTextAlignmentCenter;
        _iconLabel.layer.cornerRadius = 11.0;
        _iconLabel.layer.masksToBounds = YES;
        [_cardView addSubview:_iconLabel];

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeScaleAspectFill;
        _iconView.layer.cornerRadius = 11.0;
        _iconView.layer.masksToBounds = YES;
        _iconView.layer.borderWidth = 0.5;
        _iconView.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.08].CGColor;
        _iconView.hidden = YES;
        [_cardView addSubview:_iconView];

        _nameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _nameLabel.backgroundColor = [UIColor clearColor];
        _nameLabel.font = [UIFont boldSystemFontOfSize:16.0];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_cardView addSubview:_nameLabel];

        _topBadgeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _topBadgeLabel.text = @"置顶";
        _topBadgeLabel.font = [UIFont boldSystemFontOfSize:10.0];
        _topBadgeLabel.textColor = [UIColor whiteColor];
        _topBadgeLabel.textAlignment = NSTextAlignmentCenter;
        _topBadgeLabel.backgroundColor = ZCColorFromHex(0xEE8B16);
        _topBadgeLabel.layer.cornerRadius = 4.0;
        _topBadgeLabel.layer.masksToBounds = YES;
        [_cardView addSubview:_topBadgeLabel];

        _compatBadgeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _compatBadgeLabel.font = [UIFont boldSystemFontOfSize:10.0];
        _compatBadgeLabel.textAlignment = NSTextAlignmentCenter;
        _compatBadgeLabel.layer.cornerRadius = 4.0;
        _compatBadgeLabel.layer.masksToBounds = YES;
        [_cardView addSubview:_compatBadgeLabel];

        _metaLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _metaLabel.backgroundColor = [UIColor clearColor];
        _metaLabel.font = [UIFont systemFontOfSize:12.5];
        _metaLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_cardView addSubview:_metaLabel];

        _updateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _updateLabel.backgroundColor = [UIColor clearColor];
        _updateLabel.font = [UIFont systemFontOfSize:11.0];
        [_cardView addSubview:_updateLabel];

        _downloadsLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _downloadsLabel.backgroundColor = [UIColor clearColor];
        _downloadsLabel.font = [UIFont systemFontOfSize:11.0];
        _downloadsLabel.textAlignment = NSTextAlignmentRight;
        [_cardView addSubview:_downloadsLabel];

        _checkLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _checkLabel.font = [UIFont boldSystemFontOfSize:15.0];
        _checkLabel.textAlignment = NSTextAlignmentCenter;
        _checkLabel.layer.cornerRadius = 13.0;
        _checkLabel.layer.masksToBounds = YES;
        [_cardView addSubview:_checkLabel];

        _iconLabel.userInteractionEnabled = NO;
        _iconView.userInteractionEnabled = NO;
        _cardView.userInteractionEnabled = NO;
        for (UIView *v in @[_nameLabel, _topBadgeLabel, _compatBadgeLabel, _metaLabel, _updateLabel, _downloadsLabel, _checkLabel]) {
            v.userInteractionEnabled = NO;
        }
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.iconURL = nil;
    self.iconView.image = nil;
    self.iconView.hidden = YES;
    self.iconLabel.hidden = NO;
}

- (void)configureWithApp:(NSDictionary *)app selected:(BOOL)selected {
    NSString *name = ZCStringValue(app[@"name"]);
    if (name.length == 0) name = @"AppDoge 软件";
    self.nameLabel.text = name;
    self.nameLabel.textColor = ZCTextColor();
    self.iconLabel.text = ZCInitialForName(name);
    self.iconLabel.backgroundColor = ZCAvatarColorForName(name);

    NSString *versionText = nil;
    NSString *compat = nil;
    ZCAppDogeParseVersion(app, &versionText, &compat);
    NSString *sizeText = ZCStringValue(app[@"size_text"]);
    NSMutableArray *meta = [NSMutableArray array];
    if (versionText.length > 0) [meta addObject:versionText];
    if (sizeText.length > 0) [meta addObject:sizeText];
    if (meta.count == 0) [meta addObject:@"AppDoge 官方软件库"];
    self.metaLabel.text = [meta componentsJoinedByString:@"  ·  "];
    self.metaLabel.textColor = ZCMutedTextColor();
    self.updateLabel.text = ZCAppDogeUpdateShortText(app);
    self.updateLabel.textColor = ZCMutedTextColor();
    self.downloadsLabel.text = ZCAppDogeDownloadsText([app[@"downloads"] integerValue]);
    self.downloadsLabel.textColor = ZCPrimaryBlueColor();

    self.topBadgeLabel.hidden = [app[@"is_top"] integerValue] <= 0;
    self.compatBadgeLabel.hidden = compat.length == 0;
    self.compatBadgeLabel.text = compat ?: @"";
    self.compatBadgeLabel.textColor = ZCPrimaryBlueColor();
    self.compatBadgeLabel.backgroundColor = [ZCPrimaryBlueColor() colorWithAlphaComponent:ZCIsFlatStyle() ? 0.12 : 0.16];

    NSString *icon = ZCStringValue(app[@"icon_url"]);
    self.iconURL = icon.length > 0 ? icon : nil;
    self.iconView.image = nil;
    self.iconView.hidden = YES;
    self.iconLabel.hidden = NO;
    if (icon.length > 0) {
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        [[ZCImageLoader sharedLoader] loadImageForContent:icon maxPixelSize:120.0 completion:^(UIImage *image) {
            ZCAppDogeAppCell *strongSelf = [weakSelf object];
            if (!strongSelf || !image || ![strongSelf.iconURL isEqualToString:icon]) return;
            strongSelf.iconView.alpha = 1.0;
            strongSelf.iconView.image = image;
            strongSelf.iconView.hidden = NO;
            strongSelf.iconLabel.hidden = YES;
        }];
    }
    [self applyCardVisualsSelected:selected];
    [self setNeedsLayout];
}

- (void)setCardSelected:(BOOL)selected {
    [UIView animateWithDuration:0.15 animations:^{
        [self applyCardVisualsSelected:selected];
        self.checkLabel.alpha = selected ? 1.0 : 0.92;
    }];
}

- (void)applyCardVisualsSelected:(BOOL)selected {
    _cardSelected = selected;
    BOOL flat = ZCIsFlatStyle();
    BOOL dark = ZCIsDarkModeEnabled();
    if (selected) {
        self.cardView.backgroundColor = [ZCPrimaryBlueColor() colorWithAlphaComponent:(dark ? 0.20 : (flat ? 0.09 : 0.12))];
        self.cardView.layer.borderColor = ZCPrimaryBlueColor().CGColor;
        self.cardView.layer.borderWidth = 1.6;
        self.checkLabel.text = @"✓";
        self.checkLabel.textColor = [UIColor whiteColor];
        self.checkLabel.backgroundColor = ZCPrimaryBlueColor();
        self.checkLabel.layer.borderWidth = 0.0;
    } else {
        self.cardView.backgroundColor = ZCSurfaceColor();
        self.cardView.layer.borderColor = ZCSeparatorColor().CGColor;
        self.cardView.layer.borderWidth = flat ? 0.5 : 0.8;
        self.checkLabel.text = @"";
        self.checkLabel.backgroundColor = [UIColor clearColor];
        self.checkLabel.layer.borderColor = [ZCMutedTextColor() colorWithAlphaComponent:0.45].CGColor;
        self.checkLabel.layer.borderWidth = 1.2;
    }
    self.cardView.layer.shadowColor = [UIColor blackColor].CGColor;
    self.cardView.layer.shadowOpacity = flat ? 0.0f : (dark ? 0.35f : 0.10f);
    self.cardView.layer.shadowRadius = 2.5f;
    self.cardView.layer.shadowOffset = CGSizeMake(0.0, 1.5);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.cardView.frame = CGRectMake(10.0, 4.0, MAX(0.0, w - 20.0), kZCAppPickerCardHeight);
    CGFloat cw = self.cardView.bounds.size.width;
    self.iconLabel.frame = CGRectMake(14.0, 18.0, 54.0, 54.0);
    self.iconView.frame = self.iconLabel.frame;

    CGFloat checkX = cw - 14.0 - 26.0;
    self.checkLabel.frame = CGRectMake(checkX, 32.0, 26.0, 26.0);
    CGFloat textLeft = 80.0;
    CGFloat rightLimit = checkX - 12.0;

    if (!self.topBadgeLabel.hidden) {
        self.topBadgeLabel.frame = CGRectMake(rightLimit - 34.0, 13.0, 34.0, 19.0);
        rightLimit -= 40.0;
    }
    if (!self.compatBadgeLabel.hidden) {
        CGSize size = [self.compatBadgeLabel.text sizeWithFont:self.compatBadgeLabel.font];
        CGFloat bw = MIN(86.0, MAX(34.0, ceil(size.width) + 12.0));
        self.compatBadgeLabel.frame = CGRectMake(rightLimit - bw, 13.0, bw, 19.0);
        rightLimit -= (bw + 6.0);
    }
    self.nameLabel.frame = CGRectMake(textLeft, 11.0, MAX(30.0, rightLimit - textLeft), 23.0);
    self.metaLabel.frame = CGRectMake(textLeft, 36.0, MAX(30.0, cw - 14.0 - textLeft), 17.0);
    self.downloadsLabel.frame = CGRectMake(cw - 14.0 - 96.0, 57.0, 96.0, 16.0);
    self.updateLabel.frame = CGRectMake(textLeft, 57.0, MAX(30.0, cw - 14.0 - textLeft - 102.0), 16.0);
}

@end

@interface ZCAppDogePickerViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSString *peerID;
@property (nonatomic, strong) UIView *searchHeaderView;
@property (nonatomic, strong) UIImageView *searchHeaderBackgroundView;
@property (nonatomic, strong) UIView *searchHeaderLine;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UIView *infoBar;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) UIActivityIndicatorView *activityIndicator;
@property (nonatomic, strong) UIButton *refreshButton;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *emptyContainer;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIButton *retryButton;
@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UIImageView *bottomBarBackgroundView;
@property (nonatomic, strong) UIView *bottomTopLine;
@property (nonatomic, strong) UILabel *previewIconLabel;
@property (nonatomic, strong) UIImageView *previewIconView;
@property (nonatomic, strong) UILabel *previewTitleLabel;
@property (nonatomic, strong) UILabel *previewSubtitleLabel;
@property (nonatomic, strong) UIButton *sendButton;
@property (nonatomic, copy) NSString *previewIconURL;
@property (nonatomic, strong) NSArray *apps;
@property (nonatomic, strong) NSIndexPath *selectedIndexPath;
@property (nonatomic, strong) UIBarButtonItem *sendItem;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL sending;
@property (nonatomic, assign) BOOL hasErrorState;
@property (nonatomic, assign) CGFloat keyboardHeight;
@property (nonatomic, assign) NSUInteger loadGeneration;
@end

@implementation ZCAppDogePickerViewController

- (instancetype)initWithPeerID:(NSString *)peerID {
    self = [super init];
    if (self) {
        _peerID = [peerID copy];
        _apps = @[];
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (id<ZCChatService>)service {
    return [ZCChatClient sharedClient].service;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"发送 AppDoge 软件";
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.sendItem = [[UIBarButtonItem alloc] initWithTitle:@"发送" style:UIBarButtonItemStyleDone
                                                    target:self action:@selector(sendSelectedApp)];
    self.sendItem.enabled = NO;
    self.navigationItem.rightBarButtonItem = self.sendItem;

    self.searchHeaderView = [[UIView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:self.searchHeaderView];
    self.searchHeaderBackgroundView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.searchHeaderBackgroundView.contentMode = UIViewContentModeScaleToFill;
    [self.searchHeaderView addSubview:self.searchHeaderBackgroundView];
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
    self.searchBar.placeholder = @"搜索软件名称或关键词";
    self.searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchBar.delegate = (id)self;
    [self.searchHeaderView addSubview:self.searchBar];
    self.searchHeaderLine = [[UIView alloc] initWithFrame:CGRectZero];
    self.searchHeaderLine.backgroundColor = ZCSeparatorColor();
    [self.searchHeaderView addSubview:self.searchHeaderLine];

    self.infoBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.infoBar.backgroundColor = [UIColor clearColor];
    [self.view addSubview:self.infoBar];
    self.countLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.countLabel.font = [UIFont systemFontOfSize:12.0];
    self.countLabel.backgroundColor = [UIColor clearColor];
    self.countLabel.textColor = ZCMutedTextColor();
    self.countLabel.text = @"AppDoge 软件库";
    [self.infoBar addSubview:self.countLabel];
    self.activityIndicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    self.activityIndicator.hidesWhenStopped = YES;
    [self.infoBar addSubview:self.activityIndicator];
    self.refreshButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.refreshButton.titleLabel.font = [UIFont systemFontOfSize:12.0];
    [self.refreshButton setTitle:@"刷新" forState:UIControlStateNormal];
    [self.refreshButton addTarget:self action:@selector(refreshTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.infoBar addSubview:self.refreshButton];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = kZCAppPickerRowHeight;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.contentInset = UIEdgeInsetsMake(2.0, 0.0, 6.0, 0.0);
    [self.view addSubview:self.tableView];

    self.emptyContainer = [[UIView alloc] initWithFrame:CGRectZero];
    self.emptyContainer.backgroundColor = [UIColor clearColor];
    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    [self.emptyContainer addSubview:self.emptyLabel];
    self.retryButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.retryButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    [self.retryButton setTitle:@"重新加载" forState:UIControlStateNormal];
    [self.retryButton addTarget:self action:@selector(refreshTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.emptyContainer addSubview:self.retryButton];
    self.emptyContainer.hidden = YES;
    [self.view addSubview:self.emptyContainer];

    self.bottomBar = [[UIView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:self.bottomBar];
    self.bottomBarBackgroundView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.bottomBarBackgroundView.contentMode = UIViewContentModeScaleToFill;
    [self.bottomBar addSubview:self.bottomBarBackgroundView];
    self.bottomTopLine = [[UIView alloc] initWithFrame:CGRectZero];
    self.bottomTopLine.backgroundColor = ZCSeparatorColor();
    [self.bottomBar addSubview:self.bottomTopLine];

    self.previewIconLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.previewIconLabel.textColor = [UIColor whiteColor];
    self.previewIconLabel.font = [UIFont boldSystemFontOfSize:19.0];
    self.previewIconLabel.textAlignment = NSTextAlignmentCenter;
    self.previewIconLabel.layer.cornerRadius = 9.0;
    self.previewIconLabel.layer.masksToBounds = YES;
    [self.bottomBar addSubview:self.previewIconLabel];
    self.previewIconView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.previewIconView.contentMode = UIViewContentModeScaleAspectFill;
    self.previewIconView.layer.cornerRadius = 9.0;
    self.previewIconView.layer.masksToBounds = YES;
    self.previewIconView.hidden = YES;
    [self.bottomBar addSubview:self.previewIconView];

    self.previewTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.previewTitleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    self.previewTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.previewTitleLabel.backgroundColor = [UIColor clearColor];
    [self.bottomBar addSubview:self.previewTitleLabel];
    self.previewSubtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.previewSubtitleLabel.font = [UIFont systemFontOfSize:11.0];
    self.previewSubtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.previewSubtitleLabel.backgroundColor = [UIColor clearColor];
    [self.bottomBar addSubview:self.previewSubtitleLabel];

    self.sendButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.sendButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
    [self.sendButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.sendButton setTitle:@"发送" forState:UIControlStateNormal];
    [self.sendButton addTarget:self action:@selector(sendSelectedApp) forControlEvents:UIControlEventTouchUpInside];
    [self.bottomBar addSubview:self.sendButton];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillShow:)
                                                 name:ZCKeyboardWillChangeFrameNotificationName object:nil];

    [self applyTheme];
    [self layoutViews];
    [self updateSelectionUI];
    [self loadApps];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self layoutViews];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.searchBar resignFirstResponder];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutViews];
}

- (void)layoutViews {
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    if (width <= 0.0 || height <= 0.0) return;

    CGFloat searchH = kZCAppPickerSearchHeaderHeight;
    self.searchHeaderView.frame = CGRectMake(0.0, 0.0, width, searchH);
    self.searchHeaderBackgroundView.frame = self.searchHeaderView.bounds;
    self.searchBar.frame = CGRectMake(6.0, 4.0, MAX(40.0, width - 12.0), 44.0);
    self.searchHeaderLine.frame = CGRectMake(0.0, searchH - 0.5, width, 0.5);

    CGFloat infoY = searchH;
    self.infoBar.frame = CGRectMake(0.0, infoY, width, kZCAppPickerInfoBarHeight);
    self.refreshButton.frame = CGRectMake(width - 66.0, 3.0, 52.0, 24.0);
    self.activityIndicator.frame = CGRectMake(width - 94.0, 6.0, 18.0, 18.0);
    self.countLabel.frame = CGRectMake(14.0, 5.0, MAX(60.0, width - 120.0), 20.0);

    CGFloat bottomY = MAX(infoY + kZCAppPickerInfoBarHeight, height - self.keyboardHeight - kZCAppPickerBottomBarHeight);
    self.bottomBar.frame = CGRectMake(0.0, bottomY, width, kZCAppPickerBottomBarHeight);
    self.bottomBarBackgroundView.frame = self.bottomBar.bounds;
    self.bottomTopLine.frame = CGRectMake(0.0, 0.0, width, 0.5);
    self.previewIconLabel.frame = CGRectMake(14.0, 19.0, 44.0, 44.0);
    self.previewIconView.frame = self.previewIconLabel.frame;
    CGFloat sendW = 80.0;
    self.sendButton.frame = CGRectMake(width - 14.0 - sendW, 19.0, sendW, 44.0);
    CGFloat textW = MAX(50.0, width - 14.0 - sendW - 12.0 - 66.0);
    self.previewTitleLabel.frame = CGRectMake(68.0, 18.0, textW, 21.0);
    self.previewSubtitleLabel.frame = CGRectMake(68.0, 42.0, textW, 18.0);

    CGFloat tableY = infoY + kZCAppPickerInfoBarHeight;
    CGFloat tableH = MAX(0.0, bottomY - tableY);
    self.tableView.frame = CGRectMake(0.0, tableY, width, tableH);

    CGFloat boxW = MIN(280.0, width - 48.0);
    self.emptyContainer.frame = CGRectMake(floor((width - boxW) / 2.0),
                                           tableY + floor(MAX(0.0, tableH - 110.0) / 2.0),
                                           boxW, 110.0);
    self.emptyLabel.frame = CGRectMake(0.0, 0.0, boxW, 52.0);
    self.retryButton.frame = CGRectMake(floor((boxW - 112.0) / 2.0), 64.0, 112.0, 34.0);
}

- (void)styleSmallButton:(UIButton *)button primary:(BOOL)primary {
    UIColor *titleColor = primary ? [UIColor whiteColor] : ZCTextColor();
    [button setTitleColor:titleColor forState:UIControlStateNormal];
    if (ZCIsFlatStyle()) {
        [button setBackgroundImage:nil forState:UIControlStateNormal];
        button.backgroundColor = primary ? ZCPrimaryBlueColor() : ZCSurfaceColor();
        button.layer.cornerRadius = 6.0;
        button.layer.masksToBounds = YES;
        button.layer.borderWidth = primary ? 0.0 : 0.5;
        button.layer.borderColor = ZCSeparatorColor().CGColor;
    } else {
        unsigned int base = primary ? 0x2E7CF6 : (ZCIsDarkModeEnabled() ? 0x4A4A52 : 0xF4F5F8);
        ZCStyleSkeuoButton(button, base, primary);
    }
}

- (void)applyTheme {
    BOOL flat = ZCIsFlatStyle();
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.searchHeaderView.backgroundColor = flat ? ZCSurfaceColor() : [UIColor clearColor];
    self.searchHeaderBackgroundView.hidden = flat;
    self.searchHeaderBackgroundView.image = flat ? nil : ZCInputBarBackgroundImage();
    self.searchHeaderLine.backgroundColor = ZCSeparatorColor();
    self.searchBar.backgroundColor = flat ? ZCSurfaceColor() : [UIColor clearColor];
    if ([self.searchBar respondsToSelector:@selector(setBarTintColor:)]) {
        self.searchBar.barTintColor = flat ? ZCSurfaceColor() : nil;
    }
    self.tableView.backgroundColor = [UIColor clearColor];
    self.countLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.textColor = ZCMutedTextColor();
    [self styleSmallButton:self.refreshButton primary:NO];
    [self styleSmallButton:self.retryButton primary:NO];

    self.bottomBar.backgroundColor = flat ? ZCSurfaceColor() : [UIColor clearColor];
    self.bottomBarBackgroundView.hidden = flat;
    self.bottomBarBackgroundView.image = flat ? nil : ZCInputBarBackgroundImage();
    self.bottomTopLine.backgroundColor = ZCSeparatorColor();
    self.previewTitleLabel.textColor = ZCTextColor();
    self.previewSubtitleLabel.textColor = ZCMutedTextColor();
    self.previewIconLabel.backgroundColor = ZCSeparatorColor();
    self.previewIconView.layer.borderWidth = 0.5;
    self.previewIconView.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.08].CGColor;
    [self styleSmallButton:self.sendButton primary:YES];

    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
    [self updateSelectionUI];
}

- (NSDictionary *)selectedApp {
    if (!self.selectedIndexPath || self.selectedIndexPath.row < 0 ||
        self.selectedIndexPath.row >= (NSInteger)self.apps.count) {
        return nil;
    }
    id rawApp = self.apps[(NSUInteger)self.selectedIndexPath.row];
    return [rawApp isKindOfClass:[NSDictionary class]] ? (NSDictionary *)rawApp : nil;
}

- (void)updateSelectionUI {
    NSDictionary *app = [self selectedApp];
    BOOL canSend = app != nil && !self.sending;
    self.sendItem.enabled = canSend;
    self.sendButton.enabled = canSend;
    self.sendButton.alpha = canSend ? 1.0 : 0.45;
    [self.sendButton setTitle:(self.sending ? @"发送中" : @"发送") forState:UIControlStateNormal];

    if (app) {
        NSString *name = ZCStringValue(app[@"name"]);
        self.previewTitleLabel.text = name.length > 0 ? name : @"AppDoge 软件";
        NSString *versionText = nil;
        ZCAppDogeParseVersion(app, &versionText, nil);
        NSString *size = ZCStringValue(app[@"size_text"]);
        NSMutableArray *meta = [NSMutableArray arrayWithObject:@"AppDoge 软件卡片"];
        if (versionText.length > 0) [meta addObject:versionText];
        if (size.length > 0) [meta addObject:size];
        self.previewSubtitleLabel.text = [meta componentsJoinedByString:@" · "];

        self.previewIconLabel.text = ZCInitialForName(self.previewTitleLabel.text);
        self.previewIconLabel.backgroundColor = ZCAvatarColorForName(self.previewTitleLabel.text);
        NSString *icon = ZCStringValue(app[@"icon_url"]);
        self.previewIconURL = icon.length > 0 ? icon : nil;
        self.previewIconView.image = nil;
        self.previewIconView.hidden = YES;
        self.previewIconLabel.hidden = NO;
        if (icon.length > 0) {
            ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
            [[ZCImageLoader sharedLoader] loadImageForContent:icon maxPixelSize:100.0 completion:^(UIImage *image) {
                ZCAppDogePickerViewController *strongSelf = [weakSelf object];
                if (!strongSelf || !image || ![strongSelf.previewIconURL isEqualToString:icon]) return;
                strongSelf.previewIconView.image = image;
                strongSelf.previewIconView.hidden = NO;
                strongSelf.previewIconLabel.hidden = YES;
            }];
        }
    } else {
        self.previewIconURL = nil;
        self.previewIconView.image = nil;
        self.previewIconView.hidden = YES;
        self.previewIconLabel.text = @"A";
        self.previewIconLabel.backgroundColor = [ZCPrimaryBlueColor() colorWithAlphaComponent:0.55];
        self.previewIconLabel.hidden = NO;
        self.previewTitleLabel.text = @"尚未选择软件";
        self.previewSubtitleLabel.text = @"点选上方软件卡片，这里可预览卡片效果";
    }

    NSString *keyword = [self.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (self.loading && self.apps.count == 0) {
        self.countLabel.text = @"正在加载 AppDoge 软件库…";
    } else if (keyword.length > 0) {
        self.countLabel.text = [NSString stringWithFormat:@"“%@” 共 %lu 款", keyword, (unsigned long)self.apps.count];
    } else {
        self.countLabel.text = [NSString stringWithFormat:@"AppDoge 精选软件 · %lu 款", (unsigned long)self.apps.count];
    }
}

- (void)setLoadingState:(BOOL)loading {
    self.loading = loading;
    self.refreshButton.enabled = !loading;
    self.refreshButton.alpha = loading ? 0.5 : 1.0;
    if (loading) {
        self.activityIndicator.hidden = NO;
        [self.activityIndicator startAnimating];
    } else {
        [self.activityIndicator stopAnimating];
        self.activityIndicator.hidden = YES;
    }
    [self updateSelectionUI];
}

- (void)loadApps {
    if (self.loading) return;
    id<ZCChatService> service = [self service];
    if (!service) {
        self.hasErrorState = YES;
        self.emptyLabel.text = @"当前未连接服务器\n请稍后再试";
        self.retryButton.hidden = NO;
        self.emptyContainer.hidden = NO;
        return;
    }
    self.hasErrorState = NO;
    [self setLoadingState:YES];
    if (self.apps.count == 0) {
        self.emptyLabel.text = @"正在加载软件列表…";
        self.retryButton.hidden = YES;
        self.emptyContainer.hidden = NO;
    } else {
        self.emptyContainer.hidden = YES;
    }
    NSString *keyword = [self.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    NSUInteger gen = ++self.loadGeneration;
    NSNumber *previousAppID = [[self selectedApp] objectForKey:@"id"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service fetchAppDogeAppsWithKeyword:keyword completion:^(NSArray *apps, NSError *error) {
        void (^apply)(void) = ^{
            ZCAppDogePickerViewController *strongSelf = [weakSelf object];
            if (!strongSelf || gen != strongSelf.loadGeneration) return;
            [strongSelf setLoadingState:NO];
            NSArray *rawApps = [apps isKindOfClass:[NSArray class]] ? apps : @[];
            NSMutableArray *safeApps = [NSMutableArray arrayWithCapacity:rawApps.count];
            for (id rawApp in rawApps) {
                if ([rawApp isKindOfClass:[NSDictionary class]]) [safeApps addObject:rawApp];
            }
            strongSelf.apps = [safeApps copy];
            strongSelf.selectedIndexPath = nil;
            if (previousAppID && !error) {
                for (NSUInteger i = 0; i < strongSelf.apps.count; i++) {
                    NSDictionary *appItem = strongSelf.apps[i];
                    id aid = [appItem isKindOfClass:[NSDictionary class]] ? appItem[@"id"] : nil;
                    if ([aid isEqual:previousAppID]) {
                        strongSelf.selectedIndexPath = [NSIndexPath indexPathForRow:(NSInteger)i inSection:0];
                        break;
                    }
                }
            }
            strongSelf.hasErrorState = (error != nil);
            if (error) {
                strongSelf.emptyLabel.text = [NSString stringWithFormat:@"加载失败\n%@", error.localizedDescription ?: @"网络异常，请检查网络后重试"];
                strongSelf.retryButton.hidden = NO;
                strongSelf.emptyContainer.hidden = NO;
            } else if (strongSelf.apps.count == 0) {
                strongSelf.emptyLabel.text = keyword.length > 0 ? @"没有找到匹配的软件\n换个关键词试试" : @"暂无可用软件";
                strongSelf.retryButton.hidden = (keyword.length == 0);
                strongSelf.emptyContainer.hidden = NO;
            } else {
                strongSelf.emptyContainer.hidden = YES;
            }
            [strongSelf updateSelectionUI];
            [strongSelf.tableView reloadData];
        };
        if ([NSThread isMainThread]) {
            apply();
        } else {
            dispatch_async(dispatch_get_main_queue(), apply);
        }
    }];
}

- (void)refreshTapped {
    [self.searchBar resignFirstResponder];
    [self loadApps];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    [self loadApps];
}

- (void)keyboardWillShow:(NSNotification *)notification {
    NSValue *frameValue = notification.userInfo[UIKeyboardFrameEndUserInfoKey];
    CGRect keyboardFrame = CGRectZero;
    if ([frameValue isKindOfClass:[NSValue class]]) {
        [frameValue getValue:&keyboardFrame];
    }
    keyboardFrame = [self.view convertRect:keyboardFrame fromView:nil];
    self.keyboardHeight = MAX(0.0, self.view.bounds.size.height - CGRectGetMinY(keyboardFrame));
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:(duration > 0.0 ? duration : 0.25) animations:^{
        [self layoutViews];
    }];
}

- (void)keyboardWillHide:(NSNotification *)notification {
    self.keyboardHeight = 0.0;
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:(duration > 0.0 ? duration : 0.25) animations:^{
        [self layoutViews];
    }];
}

- (void)sendSelectedApp {
    NSDictionary *app = [self selectedApp];
    if (self.sending || !app) return;
    id<ZCChatService> service = [self service];
    if (!service) {
        ZCShowAlert(@"无法发送", @"当前未连接服务器");
        return;
    }
    [self.searchBar resignFirstResponder];
    self.sending = YES;
    [self updateSelectionUI];
    [ZCHUD showWithText:@"正在发送软件卡片…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service sendAppDogeApp:app toPeer:self.peerID completion:^(ZCMessage *message, NSError *error) {
        void (^finish)(void) = ^{
            [ZCHUD hide];
            ZCAppDogePickerViewController *strongSelf = [weakSelf object];
            if (!strongSelf) return;
            strongSelf.sending = NO;
            [strongSelf updateSelectionUI];
            if (error) {
                ZCShowAlert(@"发送失败", error.localizedDescription ?: @"软件卡片未能发送");
                return;
            }
            [ZCHUD showToastWithText:@"已发送"];
            [strongSelf.navigationController popViewControllerAnimated:YES];
        };
        if ([NSThread isMainThread]) {
            finish();
        } else {
            dispatch_async(dispatch_get_main_queue(), finish);
        }
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.apps.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const reuseID = @"ZCAppDogeAppCardCell";
    ZCAppDogeAppCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseID];
    if (!cell) {
        cell = [[ZCAppDogeAppCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuseID];
    }
    if ((NSUInteger)indexPath.row < self.apps.count) {
        id rawApp = self.apps[(NSUInteger)indexPath.row];
        if ([rawApp isKindOfClass:[NSDictionary class]]) {
            NSDictionary *app = (NSDictionary *)rawApp;
            BOOL selected = [indexPath isEqual:self.selectedIndexPath];
            [cell configureWithApp:app selected:selected];
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row < 0 || indexPath.row >= (NSInteger)self.apps.count) return;
    [self.searchBar resignFirstResponder];
    NSIndexPath *old = self.selectedIndexPath;
    self.selectedIndexPath = indexPath;
    if (old && ![old isEqual:indexPath] && old.row >= 0 && old.row < (NSInteger)self.apps.count) {
        ZCAppDogeAppCell *oldCell = (ZCAppDogeAppCell *)[tableView cellForRowAtIndexPath:old];
        if ([oldCell isKindOfClass:[ZCAppDogeAppCell class]]) {
            [oldCell setCardSelected:NO];
        }
    }
    ZCAppDogeAppCell *newCell = (ZCAppDogeAppCell *)[tableView cellForRowAtIndexPath:indexPath];
    if ([newCell isKindOfClass:[ZCAppDogeAppCell class]]) {
        [newCell setCardSelected:YES];
    }
    [self updateSelectionUI];
}

@end
