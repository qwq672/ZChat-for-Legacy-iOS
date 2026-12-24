#import "ZCSettingsViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCSession.h"
#import "ZCImageLoader.h"
#import "ZCListCell.h"
#import "ZCChatViewController.h"
#import "ZCFriendInfoViewController.h"
#import "ZCPointsViewController.h"
#import "ZCTransportLogViewController.h"
#import "ZCDevicesViewController.h"
#import "ZCLegacyTextInputAlertView.h"
#import "ZCQQTheme.h"

static const NSInteger kZCSettingsAlertLogout = 101;
static const NSInteger kZCSettingsAlertClearCache = 102;
static const NSInteger kZCSettingsAlertUsername = 103;
static const NSInteger kZCSettingsActionSheetAvatar = 201;
static const NSInteger kZCSettingsActionSheetFeedback = 202;
static const NSInteger kZCSettingsActionSheetQQSkin = 204;

static NSString *ZCInvisibleUntilString(NSDate *date, BOOL invisible) {
    if (!invisible) return @"未开启";
    if (!date) return @"已开启";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"zh_CN"];
    formatter.dateFormat = @"yyyy-MM-dd HH:mm";
    return [formatter stringFromDate:date];
}

static NSString *ZCFormatByteSize(unsigned long long bytes) {
    if (bytes < 1024ULL) {
        return [NSString stringWithFormat:@"%llu B", bytes];
    }
    if (bytes < 1024ULL * 1024ULL) {
        return [NSString stringWithFormat:@"%.1f KB", bytes / 1024.0];
    }
    return [NSString stringWithFormat:@"%.1f MB", bytes / (1024.0 * 1024.0)];
}

#pragma mark - Settings Cell

@interface ZCSettingsCell : UITableViewCell
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UILabel *chevronLabel;
@property (nonatomic, strong) UILabel *avatarLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UISwitch *switchView;
@property (nonatomic, copy) NSString *currentAvatarPath;
@property (nonatomic, assign) BOOL showsAvatar;
@property (nonatomic, assign) BOOL showsSwitch;
@property (nonatomic, assign) BOOL showsChevron;
- (void)configureWithTitle:(NSString *)title value:(NSString *)value showChevron:(BOOL)showChevron;
- (void)configureWithTitle:(NSString *)title switchOn:(BOOL)on target:(id)target action:(SEL)action;
- (void)configureWithTitle:(NSString *)title avatarPath:(NSString *)avatarPath name:(NSString *)name showChevron:(BOOL)showChevron;
- (void)configureDestructiveWithTitle:(NSString *)title;
@end

@implementation ZCSettingsCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        ZCApplySkeuoCellAppearance(self);
        _titleLabel = [[UILabel alloc] init];
        _titleLabel.backgroundColor = [UIColor clearColor];
        _titleLabel.font = [UIFont systemFontOfSize:16.0];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];

        _valueLabel = [[UILabel alloc] init];
        _valueLabel.backgroundColor = [UIColor clearColor];
        _valueLabel.font = [UIFont systemFontOfSize:13.0];
        _valueLabel.textAlignment = NSTextAlignmentRight;
        _valueLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_valueLabel];

        _chevronLabel = [[UILabel alloc] init];
        _chevronLabel.backgroundColor = [UIColor clearColor];
        _chevronLabel.font = [UIFont boldSystemFontOfSize:18.0];
        _chevronLabel.textAlignment = NSTextAlignmentCenter;
        _chevronLabel.text = @"›";
        [self.contentView addSubview:_chevronLabel];

        _avatarLabel = [[UILabel alloc] init];
        _avatarLabel.backgroundColor = [UIColor whiteColor];
        _avatarLabel.textColor = [UIColor whiteColor];
        _avatarLabel.font = [UIFont boldSystemFontOfSize:14.0];
        _avatarLabel.textAlignment = NSTextAlignmentCenter;
        _avatarLabel.layer.cornerRadius = 16.0;
        _avatarLabel.layer.masksToBounds = YES;
        [self.contentView addSubview:_avatarLabel];

        _avatarImageView = [[UIImageView alloc] init];
        _avatarImageView.backgroundColor = [UIColor clearColor];
        _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarImageView.layer.cornerRadius = 16.0;
        _avatarImageView.layer.masksToBounds = YES;
        _avatarImageView.hidden = YES;
        [self.contentView addSubview:_avatarImageView];

        _switchView = [[UISwitch alloc] init];
        [_switchView sizeToFit];
        _switchView.hidden = YES;
        [self.contentView addSubview:_switchView];
    }
    return self;
}

- (void)resetContent {
    self.showsAvatar = NO;
    self.showsSwitch = NO;
    self.showsChevron = NO;
    self.currentAvatarPath = nil;
    self.avatarImageView.image = nil;
    self.avatarImageView.hidden = YES;
    self.avatarLabel.hidden = YES;
    self.avatarLabel.text = @"";
    self.switchView.hidden = YES;
    self.chevronLabel.hidden = YES;
    self.valueLabel.hidden = YES;
    self.valueLabel.text = @"";
    self.titleLabel.textColor = ZCTextColor();
    self.valueLabel.textColor = ZCMutedTextColor();
    self.chevronLabel.textColor = ZCMutedTextColor();
    self.backgroundColor = ZCSurfaceColor();
    self.contentView.backgroundColor = ZCSurfaceColor();
    [self.switchView removeTarget:nil action:NULL forControlEvents:UIControlEventValueChanged];
}

- (void)configureWithTitle:(NSString *)title value:(NSString *)value showChevron:(BOOL)showChevron {
    [self resetContent];
    self.selectionStyle = UITableViewCellSelectionStyleGray;
    self.showsChevron = showChevron;
    self.chevronLabel.hidden = !showChevron;
    self.titleLabel.text = title;
    self.valueLabel.text = value ?: @"";
    self.valueLabel.hidden = (value.length == 0);
    [self setNeedsLayout];
}

- (void)configureWithTitle:(NSString *)title switchOn:(BOOL)on target:(id)target action:(SEL)action {
    [self resetContent];
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.showsSwitch = YES;
    self.titleLabel.text = title;
    self.switchView.hidden = NO;
    self.switchView.on = on;
    if ([self.switchView respondsToSelector:@selector(setOnTintColor:)]) {
        self.switchView.onTintColor = ZCPrimaryBlueColor();
    }
    if (target && action) {
        [self.switchView addTarget:target action:action forControlEvents:UIControlEventValueChanged];
    }
    [self setNeedsLayout];
}

- (void)configureWithTitle:(NSString *)title avatarPath:(NSString *)avatarPath name:(NSString *)name showChevron:(BOOL)showChevron {
    [self resetContent];
    self.selectionStyle = UITableViewCellSelectionStyleGray;
    self.showsAvatar = YES;
    self.showsChevron = showChevron;
    self.chevronLabel.hidden = !showChevron;
    self.titleLabel.text = title;

    NSString *displayName = name.length > 0 ? name : @"我";
    NSString *trimmed = [avatarPath stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    self.currentAvatarPath = trimmed ?: @"";
    self.avatarLabel.hidden = NO;
    self.avatarLabel.text = ZCInitialForName(displayName);
    self.avatarLabel.backgroundColor = ZCAvatarColorForName(displayName);
    self.avatarImageView.hidden = YES;
    if (trimmed.length > 0) {
        UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:trimmed maxPixelSize:64.0];
        if (cached) {
            self.avatarImageView.image = cached;
            self.avatarImageView.hidden = NO;
            self.avatarLabel.hidden = YES;
        } else {
            ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
            [[ZCImageLoader sharedLoader] loadImageForContent:trimmed maxPixelSize:64.0 completion:^(UIImage *image) {
                ZCSettingsCell *strongSelf = [weakSelf object];
                if (!strongSelf || ![strongSelf.currentAvatarPath isEqualToString:trimmed]) {
                    return;
                }
                if (image) {
                    strongSelf.avatarImageView.image = image;
                    strongSelf.avatarImageView.hidden = NO;
                    strongSelf.avatarLabel.hidden = YES;
                }
            }];
        }
    }
    [self setNeedsLayout];
}

- (void)configureDestructiveWithTitle:(NSString *)title {
    [self resetContent];
    self.selectionStyle = UITableViewCellSelectionStyleGray;
    self.titleLabel.text = title;
    self.titleLabel.textColor = ZCWarningRedColor();
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width;
    CGFloat height = self.contentView.bounds.size.height;
    if (width <= 0 || height <= 0) {
        return;
    }
    CGFloat chevronReserve = self.showsChevron ? 24.0 : 0.0;
    self.chevronLabel.frame = CGRectMake(width - 24.0, 0, 12.0, height);

    CGFloat rightEdge = width - 16.0;
    if (self.showsChevron) {
        rightEdge -= chevronReserve;
    }
    if (self.showsAvatar) {
        CGRect avatarFrame = CGRectMake(rightEdge - 32.0, (height - 32.0) / 2.0, 32.0, 32.0);
        self.avatarLabel.frame = avatarFrame;
        self.avatarImageView.frame = avatarFrame;
        self.titleLabel.frame = CGRectMake(16.0, 0, MAX(20.0, CGRectGetMinX(avatarFrame) - 16.0 - 10.0), height);
        self.valueLabel.frame = CGRectZero;
    } else if (self.showsSwitch) {
        CGSize switchSize = self.switchView.bounds.size;
        self.switchView.frame = CGRectMake(width - 12.0 - switchSize.width, (height - switchSize.height) / 2.0, switchSize.width, switchSize.height);
        self.titleLabel.frame = CGRectMake(16.0, 0, MAX(20.0, CGRectGetMinX(self.switchView.frame) - 16.0 - 10.0), height);
        self.valueLabel.frame = CGRectZero;
    } else if (!self.valueLabel.hidden) {
        CGFloat valueWidth = MIN(160.0, width * 0.5);
        self.valueLabel.frame = CGRectMake(rightEdge - valueWidth, 0, valueWidth, height);
        self.titleLabel.frame = CGRectMake(16.0, 0, MAX(20.0, CGRectGetMinX(self.valueLabel.frame) - 16.0 - 10.0), height);
    } else {
        self.titleLabel.frame = CGRectMake(16.0, 0, MAX(20.0, rightEdge - 16.0), height);
        self.valueLabel.frame = CGRectZero;
    }
}

@end

#pragma mark - About

@interface ZCAboutViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *rows;
@end

@implementation ZCAboutViewController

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
    self.title = @"关于";
    self.view.backgroundColor = ZCLightBackgroundColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);

    NSString *version = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"] ?: @"1.0";
    self.rows = @[
        @{@"title": @"官方网站", @"right": @"打开", @"url": @"https://zchat.appdoge.cn/", @"chevron": @YES},
        @{@"title": @"GitHub 仓库", @"subtitle": @"qwq672/ZChat-for-Legacy-iOS", @"right": @"打开", @"url": @"https://github.com/qwq672/ZChat-for-Legacy-iOS", @"chevron": @YES},
        @{@"title": @"客户端作者", @"right": @"qwq672", @"chevron": @NO},
        @{@"title": @"ZChat 作者", @"right": @"根浩君", @"chevron": @NO},
        @{@"title": @"兼容系统", @"right": @"iOS 5+", @"chevron": @NO},
        @{@"title": @"客户端版本", @"right": version, @"chevron": @NO}
    ];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.tableView.rowHeight = 58.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320.0, 156.0)];
    header.backgroundColor = [UIColor clearColor];
    CGFloat width = self.view.bounds.size.width;
    UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"zchat_logo.png"]];
    iconView.frame = CGRectMake((width - 78.0) / 2.0, 24.0, 78.0, 78.0);
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    [header addSubview:iconView];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 108.0, width - 32.0, 28.0)];
    titleLabel.backgroundColor = [UIColor clearColor];
    titleLabel.textColor = ZCTextColor();
    titleLabel.font = [UIFont boldSystemFontOfSize:22.0];
    titleLabel.textAlignment = NSTextAlignmentCenter;
    titleLabel.text = @"ZChat";
    [header addSubview:titleLabel];

    UILabel *versionLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 136.0, width - 32.0, 18.0)];
    versionLabel.backgroundColor = [UIColor clearColor];
    versionLabel.textColor = ZCMutedTextColor();
    versionLabel.font = [UIFont systemFontOfSize:13.0];
    versionLabel.textAlignment = NSTextAlignmentCenter;
    versionLabel.text = [NSString stringWithFormat:@"版本 %@ · 经典 iOS 聊天客户端", version];
    [header addSubview:versionLabel];
    self.tableView.tableHeaderView = header;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.rows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCListCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCListCell"];
    }
    NSDictionary *row = (NSUInteger)indexPath.row < self.rows.count ? self.rows[(NSUInteger)indexPath.row] : nil;
    BOOL chevron = [row[@"chevron"] boolValue];
    [cell configureWithTitle:row[@"title"]
                    subtitle:row[@"subtitle"]
                  avatarPath:nil
                  avatarName:nil
                   rightText:row[@"right"]
                  rightColor:ZCMutedTextColor()
                 showChevron:chevron
                 destructive:NO];
    cell.selectionStyle = row[@"url"] ? UITableViewCellSelectionStyleGray : UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ((NSUInteger)indexPath.row >= self.rows.count) return;
    NSDictionary *row = self.rows[(NSUInteger)indexPath.row];
    NSString *urlString = row[@"url"];
    if (urlString.length > 0) {
        NSURL *url = [NSURL URLWithString:urlString];
        if (url) {
            [[UIApplication sharedApplication] openURL:url];
        }
    }
}

@end

#pragma mark - Settings View Controller

@interface ZCSettingsViewController () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate, UIActionSheetDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, assign) unsigned long long cachedImageBytes;
@end

@implementation ZCSettingsViewController

- (id<ZCChatService>)service {
    return [ZCChatClient sharedClient].service;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"我";
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.tableView.rowHeight = 48.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidChange:)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(serviceDataDidChange:)
                                                 name:ZCServiceContactsDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(serviceDataDidChange:)
                                                 name:ZCServiceMessagesDidChangeNotification
                                               object:nil];
    [self applyTheme];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyTheme];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        unsigned long long bytes = [[ZCImageLoader sharedLoader] cacheSizeOnDisk];
        dispatch_async(dispatch_get_main_queue(), ^{
            ZCSettingsViewController *strongSelf = [weakSelf object];
            if (!strongSelf) return;
            strongSelf.cachedImageBytes = bytes;
            [strongSelf.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:1 inSection:2]] withRowAnimation:UITableViewRowAnimationNone];
        });
    });
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
}

- (void)themeDidChange:(NSNotification *)notification {
    if ([NSThread isMainThread]) {
        [self applyTheme];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self applyTheme];
        });
    }
}

- (void)serviceDataDidChange:(NSNotification *)notification {
    // 聊天消息无需重载整个“我”页面；账号/联系人变化才刷新。
    if ([notification.name isEqualToString:ZCServiceMessagesDidChangeNotification]) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.tableView reloadData];
    });
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 5;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 8;
    if (section == 1) return 4;
    if (section == 2) return 4;
    if (section == 3) return 2;
    return 1;
}

- (NSString *)sectionTitleForSection:(NSInteger)section {
    if (section == 0) return @"账号";
    if (section == 1) return @"外观与通知";
    if (section == 2) return @"通用";
    if (section == 3) return @"反馈";
    return @"";
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    CGFloat height = [self tableView:tableView heightForHeaderInSection:section];
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, height)];
    view.backgroundColor = [UIColor clearColor];
    NSString *title = [self sectionTitleForSection:section];
    if (title.length == 0) {
        return view;
    }
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 6.0, view.bounds.size.width - 32.0, 16.0)];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = ZCMutedTextColor();
    label.font = [UIFont systemFontOfSize:12.0];
    label.text = title;
    [view addSubview:label];
    return view;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section == 4) return 12.0;
    return 28.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return 0.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    UIView *view = [[UIView alloc] initWithFrame:CGRectZero];
    view.backgroundColor = [UIColor clearColor];
    return view;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCSettingsCell"];
    if (!cell) {
        cell = [[ZCSettingsCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCSettingsCell"];
    }
    id<ZCChatService> service = [self service];
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            [cell configureWithTitle:@"头像"
                          avatarPath:service.currentUserAvatar
                                name:service.currentUsername
                         showChevron:YES];
        } else if (indexPath.row == 1) {
            [cell configureWithTitle:@"用户名" value:service.currentUsername showChevron:YES];
        } else if (indexPath.row == 2) {
            [cell configureWithTitle:@"邮箱" value:(service.currentUserEmail.length > 0 ? service.currentUserEmail : @"未提供") showChevron:NO];
        } else if (indexPath.row == 3) {
            [cell configureWithTitle:@"ZeroID 管理" value:@"账号与安全" showChevron:YES];
        } else if (indexPath.row == 4) {
            [cell configureWithTitle:@"隐身模式"
                            switchOn:service.invisibleEnabled
                              target:self
                              action:@selector(invisibleSwitchChanged:)];
        } else if (indexPath.row == 5) {
            [cell configureWithTitle:@"隐身到期时间"
                               value:ZCInvisibleUntilString(service.invisibleUntil, service.invisibleEnabled)
                         showChevron:YES];
        } else if (indexPath.row == 6) {
            [cell configureWithTitle:@"账号可被搜索"
                            switchOn:service.accountSearchable
                              target:self
                              action:@selector(searchableSwitchChanged:)];
        } else {
            [cell configureWithTitle:@"登录设备管理"
                               value:@""
                         showChevron:YES];
        }
    } else if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            [cell configureWithTitle:@"深色模式"
                            switchOn:ZCIsDarkModeEnabled()
                              target:self
                              action:@selector(darkModeSwitchChanged:)];
        } else if (indexPath.row == 1) {
            [cell configureWithTitle:@"接收公告"
                            switchOn:ZCNoticeEnabled()
                              target:self
                              action:@selector(noticeSwitchChanged:)];
        } else if (indexPath.row == 2) {
            [cell configureWithTitle:@"后台消息提醒（Beta）"
                            switchOn:ZCMessageNotificationsEnabled()
                              target:self
                              action:@selector(messageNotificationSwitchChanged:)];
        } else {
            [cell configureWithTitle:@"QQ 皮肤"
                               value:ZCQQSkinName(ZCQQCurrentSkin())
                         showChevron:YES];
        }
    } else if (indexPath.section == 2) {
        if (indexPath.row == 0) {
            [cell configureWithTitle:@"Z积分"
                               value:[NSString stringWithFormat:@"%ld", (long)service.zPointsBalance]
                         showChevron:YES];
        } else if (indexPath.row == 1) {
            [cell configureWithTitle:@"清空缓存" value:ZCFormatByteSize(self.cachedImageBytes) showChevron:YES];
        } else if (indexPath.row == 2) {
            [cell configureWithTitle:@"网络诊断" value:@"mbedTLS" showChevron:YES];
        } else {
            NSString *version = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"] ?: @"1.0";
            [cell configureWithTitle:@"关于 ZChat" value:version showChevron:YES];
        }
    } else if (indexPath.section == 3) {
        if (indexPath.row == 0) {
            [cell configureWithTitle:@"反馈此客户端" value:@"" showChevron:YES];
        } else {
            [cell configureWithTitle:@"ZChat 反馈" value:(service.officialUsername.length > 0 ? service.officialUsername : @"巨信ZChat") showChevron:YES];
        }
    } else {
        [cell configureDestructiveWithTitle:@"退出登录"];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            [self changeAvatarTapped];
        } else if (indexPath.row == 1) {
            [self changeUsernameTapped];
        } else if (indexPath.row == 3) {
            NSURL *URL = [NSURL URLWithString:@"https://zeroid.appdoge.cn/"];
            if (URL) {
                [[UIApplication sharedApplication] openURL:URL];
            }
        } else if (indexPath.row == 5) {
            [self extendInvisibleTapped];
        } else if (indexPath.row == 7) {
            ZCDevicesViewController *devices = [[ZCDevicesViewController alloc] init];
            [self.navigationController pushViewController:devices animated:YES];
        }
    } else if (indexPath.section == 1) {
        if (indexPath.row == 3) {
            UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"选择 QQ 主题皮肤"
                                                             delegate:self
                                                    cancelButtonTitle:@"取消"
                                               destructiveButtonTitle:nil
                                                    otherButtonTitles:nil];
            for (NSInteger i = 0; i < 4; i++) {
                [sheet addButtonWithTitle:ZCQQSkinName(i)];
            }
            sheet.tag = kZCSettingsActionSheetQQSkin;
            ZCShowActionSheet(sheet, self.view);
        }
        return;
    } else if (indexPath.section == 2) {
        if (indexPath.row == 0) {
            ZCPointsViewController *points = [[ZCPointsViewController alloc] init];
            [self.navigationController pushViewController:points animated:YES];
        } else if (indexPath.row == 1) {
            [self clearCacheTapped];
        } else if (indexPath.row == 2) {
            ZCTransportLogViewController *logView = [[ZCTransportLogViewController alloc] init];
            [self.navigationController pushViewController:logView animated:YES];
        } else {
            ZCAboutViewController *about = [[ZCAboutViewController alloc] init];
            [self.navigationController pushViewController:about animated:YES];
        }
    } else if (indexPath.section == 3) {
        if (indexPath.row == 0) {
            [self feedbackClientTapped];
        } else {
            [self zchatFeedbackTapped];
        }
    } else {
        [self logoutTapped];
    }
}

#pragma mark - Actions

- (void)darkModeSwitchChanged:(UISwitch *)sender {
    ZCSetDarkModeEnabled(sender.isOn);
}

- (void)noticeSwitchChanged:(UISwitch *)sender {
    ZCSetNoticeEnabled(sender.isOn);
}

- (void)messageNotificationSwitchChanged:(UISwitch *)sender {
    ZCSetMessageNotificationsEnabled(sender.isOn);
}

- (void)updateInvisible:(BOOL)enabled hours:(NSInteger)hours {
    id<ZCChatService> service = [self service];
    if (!service) return;
    [ZCHUD showWithText:enabled ? @"正在更新隐身时间…" : @"正在关闭隐身…"];
    [service setInvisible:enabled hours:hours completion:^(NSError *error) {
        if (error) {
            [ZCHUD hide];
            ZCShowAlert(@"设置失败", error.localizedDescription ?: @"请稍后重试");
        } else {
            [ZCHUD showToastWithText:enabled ? @"隐身时间已更新" : @"已关闭隐身"];
        }
        [self.tableView reloadData];
    }];
}

- (void)invisibleSwitchChanged:(UISwitch *)sender {
    [self updateInvisible:sender.isOn hours:24];
}

- (void)searchableSwitchChanged:(UISwitch *)sender {
    id<ZCChatService> service = [self service];
    if (!service) return;
    sender.enabled = NO;
    [service setAccountSearchable:sender.isOn completion:^(NSError *error) {
        sender.enabled = YES;
        if (error) {
            ZCShowAlert(@"设置失败", error.localizedDescription ?: @"请稍后重试");
        }
        [self.tableView reloadData];
    }];
}

- (void)extendInvisibleTapped {
    if (![self service].invisibleEnabled) {
        ZCShowAlert(@"隐身未开启", @"请先打开“隐身模式”，默认开启 24 小时。");
        return;
    }
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"延长隐身时间"
                                                        delegate:self
                                               cancelButtonTitle:@"取消"
                                          destructiveButtonTitle:nil
                                               otherButtonTitles:@"延长 24 小时", @"延长 3 天", @"延长 7 天", @"延长 30 天", nil];
    sheet.tag = 203;
    ZCShowActionSheet(sheet, self.view);
}

- (void)changeAvatarTapped {
    UIActionSheet *sheet = nil;
    if ([UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
        sheet = [[UIActionSheet alloc] initWithTitle:@"更换头像"
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"拍照", @"从相册选择", nil];
    } else {
        sheet = [[UIActionSheet alloc] initWithTitle:@"更换头像"
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"从相册选择", nil];
    }
    sheet.tag = kZCSettingsActionSheetAvatar;
    ZCShowActionSheet(sheet, self.view);
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex < 0 || buttonIndex >= actionSheet.numberOfButtons) return;
    if (actionSheet.tag == kZCSettingsActionSheetQQSkin) {
        if (buttonIndex < 4) {
            ZCSetQQCurrentSkin(buttonIndex);
            [self.tableView reloadData];
        }
        return;
    }
    NSString *title = [actionSheet buttonTitleAtIndex:buttonIndex];
    if (actionSheet.tag == 203) {
        NSInteger hours = 0;
        if ([title isEqualToString:@"延长 24 小时"]) hours = 24;
        else if ([title isEqualToString:@"延长 3 天"]) hours = 72;
        else if ([title isEqualToString:@"延长 7 天"]) hours = 168;
        else if ([title isEqualToString:@"延长 30 天"]) hours = 720;
        if (hours > 0) {
            NSTimeInterval remaining = [[self service].invisibleUntil timeIntervalSinceNow];
            if (remaining > 0) hours += (NSInteger)ceil(remaining / 3600.0);
            [self updateInvisible:YES hours:hours];
        }
        return;
    }
    if (actionSheet.tag == kZCSettingsActionSheetFeedback) {
        if ([title isEqualToString:@"通过邮箱反馈"]) {
            [self emailFeedback];
        } else if ([title rangeOfString:@"zzz"].location != NSNotFound) {
            [self zchatClientFeedback];
        }
        return;
    }
    if ([title isEqualToString:@"拍照"]) {
        [self presentImagePickerWithSourceType:UIImagePickerControllerSourceTypeCamera];
    } else if ([title isEqualToString:@"从相册选择"]) {
        [self presentImagePickerWithSourceType:UIImagePickerControllerSourceTypePhotoLibrary];
    }
}

- (void)feedbackClientTapped {
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"反馈此客户端"
                                                        delegate:self
                                               cancelButtonTitle:@"取消"
                                              destructiveButtonTitle:nil
                                               otherButtonTitles:@"通过邮箱反馈", @"通过 ZChat 反馈（zzz）", nil];
    sheet.tag = kZCSettingsActionSheetFeedback;
    ZCShowActionSheet(sheet, self.view);
}

- (void)emailFeedback {
    NSURL *url = [NSURL URLWithString:@"mailto:b167963232@163.com"];
    if (!url || ![[UIApplication sharedApplication] openURL:url]) {
        ZCShowAlert(@"通过邮箱反馈", @"请发送邮件至 b167963232@163.com");
    }
}

- (void)zchatClientFeedback {
    id<ZCChatService> service = [self service];
    if (!service) return;
    ZCContact *contact = nil;
    for (ZCContact *item in service.contacts) {
        if ([item.chatType isEqualToString:@"private"] && [item.username caseInsensitiveCompare:@"zzz"] == NSOrderedSame) {
            contact = item;
            break;
        }
    }
    if (contact) {
        [self openFeedbackUser:contact];
        return;
    }
    [ZCHUD showWithText:@"正在查找 zzz…"];
    [service searchWithKeyword:@"zzz" completion:^(NSArray *users, NSArray *groups, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"查找失败", error.localizedDescription ?: @"无法查找反馈账号");
            return;
        }
        ZCContact *found = nil;
        for (ZCContact *user in users) {
            if ([user.username caseInsensitiveCompare:@"zzz"] == NSOrderedSame) {
                found = user;
                break;
            }
        }
        if (!found && users.count > 0) {
            found = users[0];
        }
        if (!found) {
            ZCShowAlert(@"未找到账号", @"未找到 ZChat 账号 zzz");
            return;
        }
        [self openFeedbackUser:found];
    }];
}

- (void)openFeedbackUser:(ZCContact *)contact {
    ZCContact *friendContact = nil;
    for (ZCContact *item in [self service].contacts) {
        if ([item.userID isEqualToString:contact.userID]) {
            friendContact = item;
            break;
        }
    }
    if (friendContact && friendContact.isFriend) {
        NSString *name = friendContact.displayName.length > 0 ? friendContact.displayName : friendContact.username;
        ZCChatViewController *chat = [[ZCChatViewController alloc] initWithPeerID:friendContact.userID peerName:name];
        [self.navigationController pushViewController:chat animated:YES];
    } else {
        ZCContact *target = friendContact ?: contact;
        ZCFriendInfoViewController *info = [[ZCFriendInfoViewController alloc] initWithUserID:target.userID
                                                                                        name:target.username
                                                                                      avatar:target.avatarPath
                                                                                    isFriend:target.isFriend];
        [self.navigationController pushViewController:info animated:YES];
    }
}

- (void)zchatFeedbackTapped {
    id<ZCChatService> service = [self service];
    if (!service) return;
    NSString *officialID = service.officialUserID;
    NSString *officialName = service.officialUsername.length > 0 ? service.officialUsername : @"巨信ZChat";
    if (officialID.length == 0) {
        [ZCHUD showWithText:@"正在查找官方账号…"];
        [service searchWithKeyword:officialName completion:^(NSArray *users, NSArray *groups, NSError *error) {
            [ZCHUD hide];
            if (error || users.count == 0) {
                ZCShowAlert(@"未找到官方账号", @"暂时无法打开 ZChat 反馈会话");
                return;
            }
            ZCContact *found = nil;
            for (ZCContact *user in users) {
                if ([user.username isEqualToString:officialName]) {
                    found = user;
                    break;
                }
            }
            if (!found) found = users[0];
            ZCChatViewController *chat = [[ZCChatViewController alloc] initWithPeerID:found.userID peerName:found.username];
            [self.navigationController pushViewController:chat animated:YES];
        }];
        return;
    }
    ZCChatViewController *chat = [[ZCChatViewController alloc] initWithPeerID:officialID peerName:officialName];
    [self.navigationController pushViewController:chat animated:YES];
}

- (void)presentImagePickerWithSourceType:(UIImagePickerControllerSourceType)sourceType {
    if (![UIImagePickerController isSourceTypeAvailable:sourceType]) {
        ZCShowAlert(@"无法打开", @"当前设备不支持此图片来源");
        return;
    }
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = sourceType;
    picker.delegate = self;
    picker.allowsEditing = YES;
    ZCPresentModalController(self, picker, YES);
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *image = [info objectForKey:UIImagePickerControllerEditedImage];
    if (!image) {
        image = [info objectForKey:UIImagePickerControllerOriginalImage];
    }
    ZCDismissModalController(picker, YES, ^{
        if (image) {
            [self uploadAvatarImage:image];
        }
    });
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    ZCDismissModalController(picker, YES, nil);
}

- (void)uploadAvatarImage:(UIImage *)image {
    id<ZCChatService> service = [self service];
    if (!service) {
        return;
    }
    NSData *data = [ZCImageLoader jpegDataForImage:image maxPixelSize:512.0 quality:0.82];
    if (data.length == 0) {
        ZCShowAlert(@"上传失败", @"无法读取所选图片");
        return;
    }
    if (data.length > 10 * 1024 * 1024) {
        ZCShowAlert(@"上传失败", @"图片过大，请换一张较小的图片");
        return;
    }
    NSString *localPath = [ZCImageLoader saveUploadImageData:data];
    if (localPath.length == 0) {
        ZCShowAlert(@"上传失败", @"无法保存图片");
        return;
    }
    [ZCHUD showWithText:@"正在上传头像…"];
    [service uploadAvatarData:data localPath:localPath completion:^(NSString *avatarURL, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"上传失败", error.localizedDescription ?: @"头像未能上传");
            return;
        }
        ZCShowAlert(@"头像已更新", @"个人头像修改成功");
        [self.tableView reloadData];
    }];
}

- (void)changeUsernameTapped {
    id<ZCChatService> service = [self service];
    if (!service) {
        return;
    }
    BOOL online = [[ZCChatClient sharedClient].mode isEqualToString:ZCModeOnline];
    UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"修改用户名"
                                                    message:(online ? @"需为 3-15 位中文、英文、数字或下划线" : @"请输入 1-20 个字符的昵称")
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"确定", nil];
    alert.alertViewStyle = UIAlertViewStylePlainTextInput;
    alert.tag = kZCSettingsAlertUsername;
    UITextField *field = [alert textFieldAtIndex:0];
    field.text = service.currentUsername ?: @"";
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    [alert show];
}

- (void)clearCacheTapped {
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"清空缓存"
                                                    message:@"确定要清空已缓存的图片吗？"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"清空", nil];
    alert.tag = kZCSettingsAlertClearCache;
    [alert show];
}

- (void)logoutTapped {
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"退出登录"
                                                    message:@"确定要退出当前账号吗？本地聊天记录会保留。"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"退出", nil];
    alert.tag = kZCSettingsAlertLogout;
    [alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == alertView.cancelButtonIndex) {
        return;
    }
    if (alertView.tag == kZCSettingsAlertLogout) {
        [ZCHUD showWithText:@"正在退出…"];
        [[ZCChatClient sharedClient] logoutWithCompletion:^(NSError *error) {
            [ZCHUD hide];
        }];
    } else if (alertView.tag == kZCSettingsAlertClearCache) {
        [[ZCImageLoader sharedLoader] clearCache];
        self.cachedImageBytes = 0;
        ZCShowAlert(@"缓存已清空", nil);
        [self.tableView reloadData];
    } else if (alertView.tag == kZCSettingsAlertUsername) {
        [self commitUsernameChange:[alertView textFieldAtIndex:0].text];
    }
}

- (void)commitUsernameChange:(NSString *)rawName {
    id<ZCChatService> service = [self service];
    if (!service) {
        return;
    }
    NSString *name = [rawName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL online = [[ZCChatClient sharedClient].mode isEqualToString:ZCModeOnline];
    if (online) {
        if (!ZCIsValidOnlineUsername(name)) {
            ZCShowAlert(@"无法修改", @"用户名需为 3-15 位中文、英文、数字或下划线");
            return;
        }
    } else if (name.length == 0 || name.length > 20) {
        ZCShowAlert(@"无法修改", @"昵称长度需为 1-20 个字符");
        return;
    }
    if ([name isEqualToString:service.currentUsername]) {
        return;
    }
    [ZCHUD showWithText:@"正在修改用户名…"];
    [service updateUsername:name completion:^(NSString *username, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"修改失败", error.localizedDescription ?: @"用户名未能修改");
            return;
        }
        ZCShowAlert(@"用户名已修改", [NSString stringWithFormat:@"当前用户名：%@", username ?: name]);
        [self.tableView reloadData];
    }];
}

@end
