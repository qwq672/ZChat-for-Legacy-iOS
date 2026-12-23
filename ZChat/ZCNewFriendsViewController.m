#import "ZCNewFriendsViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCListCell.h"

static const NSInteger kZCNewFriendsAlertFriend = 501;
static const NSInteger kZCNewFriendsAlertJoin = 502;

@interface ZCNewFriendsViewController () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray *friendRequests;
@property (nonatomic, strong) NSArray *joinRequests;
@property (nonatomic, copy) NSString *pendingRequestID;
@property (nonatomic, copy) NSString *pendingActionPrefix;
@end

@implementation ZCNewFriendsViewController

- (instancetype)init {
    self = [super init];
    if (self) {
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
    self.title = @"新的朋友";
    self.friendRequests = @[];
    self.joinRequests = @[];

    UIBarButtonItem *refreshButton = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                                     style:UIBarButtonItemStyleBordered
                                                                    target:self
                                                                    action:@selector(loadRequests)];
    self.navigationItem.rightBarButtonItem = refreshButton;

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 60.0;
    [self.view addSubview:self.tableView];

    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.text = @"暂无新的好友或入群请求";
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [self applyTheme];
    [self loadRequests];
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
    self.emptyLabel.frame = CGRectMake(24.0, self.view.bounds.size.height / 2.0 - 20.0, self.view.bounds.size.width - 48.0, 40.0);
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    self.emptyLabel.textColor = ZCMutedTextColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
}

- (void)loadRequests {
    id<ZCChatService> service = [self service];
    if (!service) return;
    [service fetchRequestsWithCompletion:^(NSArray *friendRequests, NSArray *joinRequests, NSError *error) {
        if (error) {
            ZCShowAlert(@"加载失败", error.localizedDescription ?: @"无法获取请求列表");
            return;
        }
        self.friendRequests = friendRequests ?: @[];
        self.joinRequests = joinRequests ?: @[];
        BOOL empty = (self.friendRequests.count == 0 && self.joinRequests.count == 0);
        self.emptyLabel.hidden = !empty;
        [self.tableView reloadData];
    }];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section == 0) return self.friendRequests.count > 0 ? 28.0 : 0.0;
    return self.joinRequests.count > 0 ? 28.0 : 0.0;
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
    label.text = (section == 0) ? @"好友请求" : @"入群请求";
    [view addSubview:label];
    return view;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)self.friendRequests.count : (NSInteger)self.joinRequests.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCListCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCListCell"];
    }
    NSDictionary *item = nil;
    NSString *subtitle = nil;
    if (indexPath.section == 0) {
        if ((NSUInteger)indexPath.row < self.friendRequests.count) item = self.friendRequests[(NSUInteger)indexPath.row];
        NSString *message = ZCStringValue(item[@"message"]);
        subtitle = message.length > 0 ? message : @"请求添加你为好友";
    } else {
        if ((NSUInteger)indexPath.row < self.joinRequests.count) item = self.joinRequests[(NSUInteger)indexPath.row];
        NSString *groupName = ZCStringValue(item[@"group_name"]);
        NSString *message = ZCStringValue(item[@"message"]);
        subtitle = [NSString stringWithFormat:@"申请加入群聊 %@%@%@", groupName, message.length > 0 ? @"：" : @"", message];
    }
    NSString *username = ZCStringValue(item[@"username"]);
    if (username.length == 0) username = @"未知用户";
    NSString *avatar = ZCStringValue(item[@"avatar"]);
    [cell configureWithTitle:username
                    subtitle:subtitle
                  avatarPath:avatar
                  avatarName:username
                   rightText:@"处理"
                  rightColor:ZCPrimaryBlueColor()
                 showChevron:YES
                 destructive:NO];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != 0 && indexPath.section != 1) return;
    NSArray *items = indexPath.section == 0 ? self.friendRequests : self.joinRequests;
    if ((NSUInteger)indexPath.row >= items.count) return;
    NSDictionary *item = items[(NSUInteger)indexPath.row];
    self.pendingRequestID = ZCStringValue(item[@"id"]);
    self.pendingActionPrefix = indexPath.section == 0 ? @"好友请求" : @"入群请求";
    NSString *username = ZCStringValue(item[@"username"]);
    NSString *message = ZCStringValue(item[@"message"]);
    NSString *detail = [NSString stringWithFormat:@"%@%@%@", username, message.length > 0 ? @"\n" : @"", message];
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:self.pendingActionPrefix
                                                    message:detail
                                                   delegate:self
                                          cancelButtonTitle:@"拒绝"
                                          otherButtonTitles:@"同意", nil];
    alert.tag = indexPath.section == 0 ? kZCNewFriendsAlertFriend : kZCNewFriendsAlertJoin;
    [alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (self.pendingRequestID.length == 0) {
        return;
    }
    id<ZCChatService> service = [self service];
    if (!service) return;
    BOOL accept = (buttonIndex != alertView.cancelButtonIndex);
    NSString *requestID = self.pendingRequestID;
    self.pendingRequestID = nil;
    [ZCHUD showWithText:@"正在处理…"];
    if (alertView.tag == kZCNewFriendsAlertFriend) {
        if (accept) {
            [service acceptFriendRequestWithID:requestID completion:^(NSError *error) {
                [ZCHUD hide];
                if (error) ZCShowAlert(@"操作失败", error.localizedDescription ?: @"无法同意好友请求");
                [self loadRequests];
            }];
        } else {
            [service rejectFriendRequestWithID:requestID completion:^(NSError *error) {
                [ZCHUD hide];
                if (error) ZCShowAlert(@"操作失败", error.localizedDescription ?: @"无法拒绝好友请求");
                [self loadRequests];
            }];
        }
    } else {
        if (accept) {
            [service acceptJoinRequestWithID:requestID completion:^(NSError *error) {
                [ZCHUD hide];
                if (error) ZCShowAlert(@"操作失败", error.localizedDescription ?: @"无法同意入群请求");
                [self loadRequests];
            }];
        } else {
            [service rejectJoinRequestWithID:requestID completion:^(NSError *error) {
                [ZCHUD hide];
                if (error) ZCShowAlert(@"操作失败", error.localizedDescription ?: @"无法拒绝入群请求");
                [self loadRequests];
            }];
        }
    }
}

@end
