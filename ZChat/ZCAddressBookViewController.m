#import "ZCAddressBookViewController.h"
#import "ZCQQTheme.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCContact.h"
#import "ZCListCell.h"
#import "ZCContactSearchViewController.h"
#import "ZCNewFriendsViewController.h"
#import "ZCFriendInfoViewController.h"
#import "ZCGroupInfoViewController.h"

@interface ZCAddressBookViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) UIButton *searchButton;
@property (nonatomic, strong) UIButton *friendRequestsButton;
@property (nonatomic, strong) UIBarButtonItem *refreshButton;
@property (nonatomic, strong) NSArray *friends;
@property (nonatomic, strong) NSArray *groups;
@end

@implementation ZCAddressBookViewController

- (id<ZCChatService>)service {
    return [ZCChatClient sharedClient].service;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"联系人";
    self.friends = @[];
    self.groups = @[];

    self.refreshButton = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                         style:UIBarButtonItemStyleBordered
                                                        target:self
                                                        action:@selector(refreshTapped)];
    self.navigationItem.leftBarButtonItem = self.refreshButton;

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.rowHeight = 60.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320.0, 56.0)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    header.backgroundColor = [UIColor clearColor];
    self.headerView = header;

    self.searchButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.searchButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    self.searchButton.titleLabel.font = [UIFont systemFontOfSize:14.0];
    self.searchButton.layer.cornerRadius = 6.0;
    self.searchButton.layer.borderWidth = 0.5;
    [self.searchButton setTitle:@"  搜索用户 / 群聊" forState:UIControlStateNormal];
    [self.searchButton addTarget:self action:@selector(searchTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:self.searchButton];

    self.friendRequestsButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.friendRequestsButton.titleLabel.font = [UIFont systemFontOfSize:13.0];
    self.friendRequestsButton.layer.cornerRadius = 6.0;
    self.friendRequestsButton.layer.borderWidth = 0.5;
    [self.friendRequestsButton setTitle:@"新的朋友" forState:UIControlStateNormal];
    [self.friendRequestsButton addTarget:self action:@selector(newFriendsTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:self.friendRequestsButton];
    self.tableView.tableHeaderView = header;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(reloadContacts)
                                                 name:ZCServiceContactsDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(reloadContacts)
                                                 name:ZCServiceMessagesDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [self applyTheme];
    [self reloadContacts];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyTheme];
    [self reloadContacts];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width;
    if (self.headerView) {
        CGRect frame = self.headerView.frame;
        frame.size.width = width;
        self.headerView.frame = frame;
        CGFloat margin = 12.0;
        CGFloat buttonY = 8.0;
        CGFloat buttonH = 34.0;
        CGFloat newW = 84.0;
        CGFloat gap = 8.0;
        self.friendRequestsButton.frame = CGRectMake(width - margin - newW, buttonY, newW, buttonH);
        self.searchButton.frame = CGRectMake(margin, buttonY, MAX(80.0, width - margin * 2.0 - newW - gap), buttonH);
    }
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    ZCQQApplySkinBackgroundToTableView(self.tableView);
    self.searchButton.backgroundColor = ZCSurfaceColor();
    self.searchButton.layer.borderColor = ZCSeparatorColor().CGColor;
    [self.searchButton setTitleColor:ZCMutedTextColor() forState:UIControlStateNormal];
    self.friendRequestsButton.backgroundColor = ZCSurfaceColor();
    self.friendRequestsButton.layer.borderColor = ZCSeparatorColor().CGColor;
    [self.friendRequestsButton setTitleColor:ZCPrimaryBlueColor() forState:UIControlStateNormal];
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    ZCApplyTabBarAppearance(self.tabBarController.tabBar);
    [self.tableView reloadData];
}

- (void)reloadContacts {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableArray *friends = [NSMutableArray array];
        NSMutableArray *groups = [NSMutableArray array];
        for (ZCContact *contact in [self service].contacts) {
            if ([contact.chatType isEqualToString:@"group"]) {
                if (contact.isMember) [groups addObject:contact];
            } else if (contact.isFriend) {
                [friends addObject:contact];
            }
        }
        self.friends = [friends copy];
        self.groups = [groups copy];
        [self.tableView reloadData];
    });
}

- (void)refreshTapped {
    id<ZCChatService> service = [self service];
    if (!service) return;
    [ZCHUD showWithText:@"正在刷新…"];
    [service fetchContactsWithCompletion:^(NSArray *contacts, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"刷新失败", error.localizedDescription ?: @"无法获取联系人");
            return;
        }
        [self reloadContacts];
    }];
}

- (void)searchTapped {
    ZCContactSearchViewController *search = [[ZCContactSearchViewController alloc] init];
    [self.navigationController pushViewController:search animated:YES];
}

- (void)newFriendsTapped {
    ZCNewFriendsViewController *friends = [[ZCNewFriendsViewController alloc] init];
    [self.navigationController pushViewController:friends animated:YES];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section == 0) return self.friends.count > 0 ? 28.0 : 0.0;
    return self.groups.count > 0 ? 28.0 : 0.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return 0.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    UIView *view = [[UIView alloc] initWithFrame:CGRectZero];
    view.backgroundColor = [UIColor clearColor];
    return view;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    CGFloat height = [self tableView:tableView heightForHeaderInSection:section];
    if (height <= 0) {
        UIView *empty = [[UIView alloc] initWithFrame:CGRectZero];
        empty.backgroundColor = [UIColor clearColor];
        return empty;
    }
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, height)];
    view.backgroundColor = [UIColor clearColor];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 6.0, view.bounds.size.width - 32.0, 16.0)];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = ZCMutedTextColor();
    label.font = [UIFont systemFontOfSize:12.0];
    label.text = (section == 0) ? @"好友" : @"群聊";
    [view addSubview:label];
    ZCQQApplyBuddyTeamHeaderToView(view, label);
    return view;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)self.friends.count : (NSInteger)self.groups.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCListCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCListCell"];
    }
    if (indexPath.section == 0) {
        ZCContact *friend = (NSUInteger)indexPath.row < self.friends.count ? self.friends[(NSUInteger)indexPath.row] : nil;
        NSString *name = friend.displayName.length > 0 ? friend.displayName : friend.username;
        [cell configureWithTitle:name
                        subtitle:friend.username
                      avatarPath:friend.avatarPath
                      avatarName:friend.username
                       rightText:(friend.online ? @"在线" : @"离线")
                      rightColor:(friend.online ? ZCOnlineGreenColor() : ZCMutedTextColor())
                     showChevron:NO
                     destructive:NO];
    } else {
        ZCContact *group = (NSUInteger)indexPath.row < self.groups.count ? self.groups[(NSUInteger)indexPath.row] : nil;
        NSString *subtitle = group.memberCount > 0 ? [NSString stringWithFormat:@"%ld 名成员", (long)group.memberCount] : @"群聊";
        [cell configureWithTitle:group.username
                        subtitle:subtitle
                      avatarPath:group.avatarPath
                      avatarName:group.username
                       rightText:nil
                      rightColor:nil
                     showChevron:YES
                     destructive:NO];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        if ((NSUInteger)indexPath.row >= self.friends.count) return;
        ZCContact *friend = self.friends[(NSUInteger)indexPath.row];
        ZCFriendInfoViewController *info = [[ZCFriendInfoViewController alloc] initWithUserID:friend.userID
                                                                                        name:friend.username
                                                                                      avatar:friend.avatarPath
                                                                                    isFriend:YES];
        [self.navigationController pushViewController:info animated:YES];
    } else {
        if (indexPath.section != 1 || (NSUInteger)indexPath.row >= self.groups.count) return;
        ZCContact *group = self.groups[(NSUInteger)indexPath.row];
        ZCGroupInfoViewController *info = [[ZCGroupInfoViewController alloc] initWithGroup:group];
        [self.navigationController pushViewController:info animated:YES];
    }
}

@end
