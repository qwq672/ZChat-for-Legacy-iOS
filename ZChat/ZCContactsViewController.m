#import "ZCContactsViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCSession.h"
#import "ZCChatViewController.h"
#import "ZCBootTrace.h"
#import "ZCImageLoader.h"
#import "ZCSettingsViewController.h"
#import "ZCContactSearchViewController.h"
#import "ZCNewFriendsViewController.h"
#import "ZCPullRefreshHeader.h"
#import <objc/message.h>

@interface ZCContactCell : UITableViewCell
@property (nonatomic, strong) UILabel *avatarLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, copy) NSString *currentAvatarPath;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *previewLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UIView *onlineDot;
- (void)configureWithContact:(ZCContact *)contact;
@end

@implementation ZCContactCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleGray;
        self.backgroundColor = ZCSurfaceColor();

        _avatarLabel = [[UILabel alloc] init];
        _avatarLabel.backgroundColor = [UIColor whiteColor];
        _avatarLabel.textColor = [UIColor whiteColor];
        _avatarLabel.font = [UIFont boldSystemFontOfSize:17.0];
        _avatarLabel.textAlignment = NSTextAlignmentCenter;
        _avatarLabel.layer.cornerRadius = 22.0;
        _avatarLabel.layer.masksToBounds = YES;
        [self.contentView addSubview:_avatarLabel];

        _avatarImageView = [[UIImageView alloc] init];
        _avatarImageView.backgroundColor = [UIColor clearColor];
        _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarImageView.layer.cornerRadius = 22.0;
        _avatarImageView.layer.masksToBounds = YES;
        _avatarImageView.hidden = YES;
        [self.contentView addSubview:_avatarImageView];

        _onlineDot = [[UIView alloc] init];
        _onlineDot.layer.cornerRadius = 4.0;
        _onlineDot.backgroundColor = ZCColorFromHex(0xC7C7CC);
        [self.contentView addSubview:_onlineDot];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.backgroundColor = [UIColor clearColor];
        _nameLabel.textColor = ZCTextColor();
        _nameLabel.font = [UIFont systemFontOfSize:16.0];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_nameLabel];

        _timeLabel = [[UILabel alloc] init];
        _timeLabel.backgroundColor = [UIColor clearColor];
        _timeLabel.textColor = ZCMutedTextColor();
        _timeLabel.font = [UIFont systemFontOfSize:11.0];
        _timeLabel.textAlignment = NSTextAlignmentRight;
        [self.contentView addSubview:_timeLabel];

        _previewLabel = [[UILabel alloc] init];
        _previewLabel.backgroundColor = [UIColor clearColor];
        _previewLabel.textColor = ZCMutedTextColor();
        _previewLabel.font = [UIFont systemFontOfSize:13.0];
        _previewLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_previewLabel];

        _badgeLabel = [[UILabel alloc] init];
        _badgeLabel.backgroundColor = ZCWarningRedColor();
        _badgeLabel.textColor = [UIColor whiteColor];
        _badgeLabel.font = [UIFont boldSystemFontOfSize:11.0];
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.layer.cornerRadius = 9.0;
        _badgeLabel.layer.masksToBounds = YES;
        _badgeLabel.hidden = YES;
        [self.contentView addSubview:_badgeLabel];
    }
    return self;
}

- (void)configureWithContact:(ZCContact *)contact {
    BOOL isGroup = [contact.chatType isEqualToString:@"group"];
    NSString *displayName = contact.displayName.length > 0 ? contact.displayName : contact.username;
    self.backgroundColor = contact.pinned ? ZCLightBackgroundColor() : ZCSurfaceColor();
    self.contentView.backgroundColor = self.backgroundColor;
    self.nameLabel.textColor = ZCTextColor();
    self.timeLabel.textColor = ZCMutedTextColor();
    self.badgeLabel.backgroundColor = ZCWarningRedColor();
    self.avatarLabel.text = isGroup ? @"群" : ZCInitialForName(displayName);
    self.avatarLabel.backgroundColor = ZCAvatarColorForName(displayName);

    NSString *avatarPath = contact.avatarPath ?: @"";
    self.currentAvatarPath = avatarPath;
    self.avatarImageView.alpha = 1.0;
    self.avatarImageView.image = nil;
    self.avatarImageView.hidden = YES;
    if (avatarPath.length > 0) {
        UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:avatarPath maxPixelSize:88.0];
        if (cached) {
            self.avatarImageView.image = cached;
            self.avatarImageView.hidden = NO;
        } else {
            ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
            [[ZCImageLoader sharedLoader] loadImageForContent:avatarPath maxPixelSize:88.0 completion:^(UIImage *image) {
                ZCContactCell *strongSelf = [weakSelf object];
                if (!strongSelf || ![strongSelf.currentAvatarPath isEqualToString:avatarPath]) {
                    return;
                }
                if (image) {
                    strongSelf.avatarImageView.alpha = 0.0;
                    strongSelf.avatarImageView.image = image;
                    strongSelf.avatarImageView.hidden = NO;
                    [UIView animateWithDuration:0.18
                                          delay:0.0
                                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                                     animations:^{
                                         strongSelf.avatarImageView.alpha = 1.0;
                                     }
                                     completion:nil];
                }
            }];
        }
    }

    self.nameLabel.text = displayName;
    self.nameLabel.font = contact.unreadCount > 0 ? [UIFont boldSystemFontOfSize:16.0] : [UIFont systemFontOfSize:16.0];
    self.onlineDot.hidden = isGroup;
    self.onlineDot.backgroundColor = contact.online ? ZCOnlineGreenColor() : ZCSeparatorColor();

    self.previewLabel.text = contact.lastMessage.length > 0 ? contact.lastMessage : @"还没有消息，点击开始聊天";
    if (contact.muted) {
        NSString *pv = self.previewLabel.text ?: @"";
        self.previewLabel.text = pv.length > 0 ? [@"[免打扰] " stringByAppendingString:pv] : @"[免打扰]";
    }
    self.previewLabel.textColor = contact.lastMessage.length > 0 ? ZCMutedTextColor() : [ZCMutedTextColor() colorWithAlphaComponent:0.65];

    self.timeLabel.text = contact.lastTime ? ZCRelativeTimeString(contact.lastTime) : @"";

    if (contact.unreadCount > 0) {
        self.badgeLabel.hidden = NO;
        NSString *badgeText = contact.unreadCount > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)contact.unreadCount];
        self.badgeLabel.text = badgeText;
    } else {
        self.badgeLabel.hidden = YES;
        self.badgeLabel.text = @"";
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width;
    if (width <= 0) {
        return;
    }
    self.avatarLabel.frame = CGRectMake(12.0, 12.0, 44.0, 44.0);
    self.avatarImageView.frame = self.avatarLabel.frame;
    self.onlineDot.frame = CGRectMake(66.0, 19.0, 8.0, 8.0);
    self.nameLabel.frame = CGRectMake(80.0, 11.0, width - 80.0 - 76.0, 22.0);
    self.timeLabel.frame = CGRectMake(width - 76.0, 13.0, 64.0, 16.0);
    self.previewLabel.frame = CGRectMake(66.0, 37.0, width - 66.0 - 52.0, 18.0);
    if (!self.badgeLabel.hidden) {
        CGFloat badgeWidth = self.badgeLabel.text.length >= 3 ? 32.0 : 22.0;
        self.badgeLabel.frame = CGRectMake(width - 12.0 - badgeWidth, 37.0, badgeWidth, 18.0);
    }
}

@end

static const NSInteger kZCContactsActionSheetPinMute = 701;

@interface ZCContactsViewController () <UITableViewDataSource, UITableViewDelegate, UIActionSheetDelegate>
@property (nonatomic, strong) ZCContact *contextContact;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *searchButton;
@property (nonatomic, strong) UIButton *friendRequestsButton;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIBarButtonItem *refreshButton;
@property (nonatomic, strong) ZCPullRefreshHeader *pullHeader;
@property (nonatomic, strong) NSArray *contacts;
@property (nonatomic, assign) BOOL refreshing;
@property (nonatomic, assign) BOOL didInitialRefresh;
@end

@implementation ZCContactsViewController

- (void)viewDidLoad {
    ZCEventTrace(@"contacts_viewDidLoad_begin");
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"消息";
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.tableView.rowHeight = 68.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(tableLongPressed:)];
    longPress.minimumPressDuration = 0.5;
    [self.tableView addGestureRecognizer:longPress];

    // 下拉回弹刷新
    self.pullHeader = [[ZCPullRefreshHeader alloc] initWithScrollView:self.tableView];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    self.pullHeader.action = ^{
        [[weakSelf object] refreshContactsWithHUD:NO];
    };

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320.0, 34.0)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    header.backgroundColor = [UIColor clearColor];
    self.headerView = header;
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(13.0, 8.0, 294.0, 18.0)];
    self.statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.statusLabel.backgroundColor = [UIColor clearColor];
    self.statusLabel.font = [UIFont systemFontOfSize:12.0];
    self.statusLabel.textColor = ZCMutedTextColor();
    [header addSubview:self.statusLabel];
    self.tableView.tableHeaderView = header;

    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.font = [UIFont systemFontOfSize:15.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.text = @"还没有会话\n可以点击左上角「刷新」重新获取";
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    self.refreshButton = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                         style:UIBarButtonItemStyleBordered
                                                        target:self
                                                        action:@selector(refreshTapped)];
    self.navigationItem.leftBarButtonItem = self.refreshButton;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(contactsDidChange:)
                                                 name:ZCServiceContactsDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(contactsDidChange:)
                                                 name:ZCServiceMessagesDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(connectionDidChange:)
                                                 name:ZCServiceConnectionDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidChange:)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [self applyTheme];
    ZCEventTrace(@"contacts_viewDidLoad_end");
}

- (void)applyTheme {
    [self applyThemeReloading:YES];
}

- (void)applyThemeReloading:(BOOL)reload {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    [self.pullHeader applyTheme];
    self.statusLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.searchButton.backgroundColor = ZCSurfaceColor();
    self.searchButton.layer.borderColor = ZCSeparatorColor().CGColor;
    [self.searchButton setTitleColor:ZCMutedTextColor() forState:UIControlStateNormal];
    self.friendRequestsButton.backgroundColor = ZCSurfaceColor();
    self.friendRequestsButton.layer.borderColor = ZCSeparatorColor().CGColor;
    [self.friendRequestsButton setTitleColor:ZCPrimaryBlueColor() forState:UIControlStateNormal];
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self updateStatusLabel];
    // viewWillAppear 紧接着会 reloadContacts，这里跳过重复的整表刷新
    if (reload) {
        [self.tableView reloadData];
    }
}

- (void)searchTapped {
    ZCContactSearchViewController *search = [[ZCContactSearchViewController alloc] init];
    [self.navigationController pushViewController:search animated:YES];
}

- (void)newFriendsTapped {
    ZCNewFriendsViewController *friends = [[ZCNewFriendsViewController alloc] init];
    [self.navigationController pushViewController:friends animated:YES];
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

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    ZCEventTrace(@"contacts_viewWillAppear");
    [super viewWillAppear:animated];
    [self applyThemeReloading:NO];
    [self reloadContacts];
    [self updateStatusLabel];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    ZCEventTrace(@"contacts_viewDidAppear");
    if (!self.didInitialRefresh) {
        self.didInitialRefresh = YES;
        [self refreshContactsSilently];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width;
    self.emptyLabel.frame = CGRectMake(24.0, self.view.bounds.size.height / 2.0 - 40.0, width - 48.0, 50.0);
    if (self.headerView) {
        CGRect headerFrame = self.headerView.frame;
        headerFrame.size.width = width;
        self.headerView.frame = headerFrame;
        self.statusLabel.frame = CGRectMake(13.0, 8.0, MAX(80.0, width - 26.0), 18.0);
    }
}

- (id<ZCChatService>)service {
    return [ZCChatClient sharedClient].service;
}

- (void)reloadContacts {
    NSArray *contacts = [self service].contacts;
    self.contacts = contacts ?: @[];
    ZCEventTrace([NSString stringWithFormat:@"contacts_reload count=%lu", (unsigned long)self.contacts.count]);
    self.emptyLabel.hidden = self.contacts.count > 0;
    [self.tableView reloadData];
    [self updateStatusLabel];
}

- (void)updateStatusLabel {
    id<ZCChatService> service = [self service];
    if (!service) {
        self.statusLabel.text = @"未登录";
        self.statusLabel.textColor = ZCMutedTextColor();
        return;
    }
    NSString *mode = [ZCChatClient sharedClient].mode;
    if ([mode isEqualToString:ZCModeOffline]) {
        self.statusLabel.text = [NSString stringWithFormat:@"离线演示 · 当前账号：%@", service.currentUsername ?: @""];
    } else if (!service.sessionOnline) {
        self.statusLabel.text = [NSString stringWithFormat:@"离线缓存 · 联网后自动同步 · 当前账号：%@", service.currentUsername ?: @""];
        self.statusLabel.textColor = ZCIsDarkModeEnabled() ? ZCColorFromHex(0xFFD60A) : ZCColorFromHex(0xC77700);
        return;
    } else if (service.connected) {
        self.statusLabel.text = [NSString stringWithFormat:@"在线 · 已连接 · 当前账号：%@", service.currentUsername ?: @""];
    } else {
        self.statusLabel.text = [NSString stringWithFormat:@"在线 · 正在重连… · 当前账号：%@", service.currentUsername ?: @""];
        self.statusLabel.textColor = ZCIsDarkModeEnabled() ? ZCColorFromHex(0xFFD60A) : ZCColorFromHex(0xC77700);
        return;
    }
    self.statusLabel.textColor = ZCMutedTextColor();
}

- (void)setRefreshing:(BOOL)refreshing {
    _refreshing = refreshing;
    self.refreshButton.enabled = !refreshing;
    self.refreshButton.title = refreshing ? @"刷新中" : @"刷新";
    if (!refreshing) {
        [self.pullHeader endRefreshing];
    }
}

#pragma mark - 下拉刷新转发

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [self.pullHeader scrollViewDidScroll:scrollView];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    [self.pullHeader scrollViewDidEndDragging:scrollView willDecelerate:decelerate];
}

- (void)refreshContactsWithHUD:(BOOL)showHUD {
    if (self.refreshing) {
        return;
    }
    id<ZCChatService> service = [self service];
    if (!service) {
        return;
    }
    if ([[ZCChatClient sharedClient].mode isEqualToString:ZCModeOnline] && !service.sessionOnline) {
        [self setRefreshing:NO];
        if (showHUD) [ZCHUD showToastWithText:@"离线模式显示本地缓存，联网后自动同步"];
        [self reloadContacts];
        return;
    }
    [self setRefreshing:YES];
    if (showHUD) {
        [ZCHUD showWithText:@"正在刷新…"];
    }
    [service fetchContactsWithCompletion:^(NSArray *contacts, NSError *error) {
        [self setRefreshing:NO];
        if (showHUD) {
            [ZCHUD hide];
        }
        ZCEventTrace(error ? @"contacts_refresh_error" : @"contacts_refresh_done");
        if (error) {
            if (showHUD) {
                if ([[ZCChatClient sharedClient].mode isEqualToString:ZCModeOnline] && !service.sessionOnline) {
                    [ZCHUD showToastWithText:@"网络不可用，联网后会自动同步"];
                } else {
                    ZCShowAlert(@"刷新失败", error.localizedDescription ?: @"无法获取最新联系人");
                }
            }
            return;
        }
        [self reloadContacts];
    }];
}

- (void)refreshContactsSilently {
    [self refreshContactsWithHUD:NO];
}

- (void)refreshTapped {
    [self refreshContactsWithHUD:YES];
}

- (void)settingsTapped {
    ZCSettingsViewController *settings = [[ZCSettingsViewController alloc] init];
    [self.navigationController pushViewController:settings animated:YES];
}

#pragma mark - Notifications

- (void)contactsDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self reloadContacts];
    });
}

- (void)connectionDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateStatusLabel];
    });
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.contacts.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCContactCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCContactCell"];
    if (!cell) {
        cell = [[ZCContactCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCContactCell"];
    }
    ZCContact *contact = (NSUInteger)indexPath.row < self.contacts.count ? self.contacts[(NSUInteger)indexPath.row] : nil;
    if (contact) [cell configureWithContact:contact];
    return cell;
}

- (void)tableLongPressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    CGPoint point = [gesture locationInView:self.tableView];
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:point];
    if (!indexPath || (NSUInteger)indexPath.row >= self.contacts.count) return;
    ZCContact *contact = self.contacts[(NSUInteger)indexPath.row];
    if (!contact || [self.service respondsToSelector:@selector(togglePinChatWithPeerID:completion:)] == NO) return;
    self.contextContact = contact;
    NSString *pinTitle = contact.pinned ? @"取消置顶" : @"置顶会话";
    NSString *muteTitle = contact.muted ? @"关闭免打扰" : @"开启免打扰";
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:(contact.displayName.length > 0 ? contact.displayName : contact.username)
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                         destructiveButtonTitle:nil
                                              otherButtonTitles:pinTitle, muteTitle, nil];
    sheet.tag = kZCContactsActionSheetPinMute;
    ZCShowActionSheet(sheet, self.view);
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (actionSheet.tag != kZCContactsActionSheetPinMute) return;
    if (buttonIndex == actionSheet.cancelButtonIndex) return;
    ZCContact *contact = self.contextContact;
    id<ZCChatService> service = [self service];
    if (!contact || !service) return;
    ZCErrorCompletion done = ^(NSError *error) {
        if (error) ZCShowAlert(@"操作失败", error.localizedDescription ?: @"请稍后重试");
        else [self reloadContacts];
    };
    if (buttonIndex == 0) {
        [service togglePinChatWithPeerID:contact.userID completion:done];
    } else if (buttonIndex == 1) {
        [service toggleMuteChatWithPeerID:contact.userID completion:done];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != 0 || indexPath.row < 0 || indexPath.row >= (NSInteger)self.contacts.count) {
        return;
    }
    ZCContact *contact = self.contacts[(NSUInteger)indexPath.row];
    ZCChatViewController *chat = [[ZCChatViewController alloc] initWithPeerID:contact.userID
                                                                   peerName:contact.displayName.length > 0 ? contact.displayName : contact.username];
    if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad && self.splitViewController) {
        UISplitViewController *split = self.splitViewController;
        NSArray *columns = split.viewControllers;
        id master = columns.count > 0 ? columns[0] : self.navigationController;
        // iOS 8+ 竖屏折叠状态下分栏仅有一列，重建两列会引发折叠/布局异常；
        // 此时直接在主导航栈 push 聊天页，保证点击会话可用且不闪退。
        BOOL collapsed = NO;
        if ([split respondsToSelector:@selector(isCollapsed)]) {
            collapsed = ((BOOL (*)(id, SEL))objc_msgSend)(split, @selector(isCollapsed));
        }
        if (collapsed) {
            if ([master isKindOfClass:[UINavigationController class]]) {
                [(UINavigationController *)master pushViewController:chat animated:YES];
            }
            return;
        }
        if ([master isKindOfClass:[UINavigationController class]]) {
            // 复用右侧详情导航栈，避免反复重建 split.viewControllers 触发额外折叠/布局抖动。
            UINavigationController *detailNav = (columns.count > 1 && [columns[1] isKindOfClass:[UINavigationController class]])
                                                ? (UINavigationController *)columns[1] : nil;
            if (detailNav) {
                [detailNav setViewControllers:@[chat] animated:NO];
            } else {
                detailNav = [[UINavigationController alloc] initWithRootViewController:chat];
                ZCApplyNavigationBarAppearance(detailNav.navigationBar);
                split.viewControllers = @[master, detailNav];
            }
        } else if (self.navigationController) {
            [self.navigationController pushViewController:chat animated:YES];
        }
    } else if (self.navigationController) {
        [self.navigationController pushViewController:chat animated:YES];
    }
}

@end
