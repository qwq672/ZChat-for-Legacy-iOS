#import "ZCContactSearchViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCListCell.h"
#import "ZCFriendInfoViewController.h"
#import "ZCGroupInfoViewController.h"
#import "ZCLegacyTextInputAlertView.h"

@interface ZCContactSearchViewController () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate>
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray *users;
@property (nonatomic, strong) NSArray *groups;
@property (nonatomic, assign) BOOL hasSearched;
@end

@implementation ZCContactSearchViewController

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
    self.title = @"添加好友 / 群聊";
    self.users = @[];
    self.groups = @[];
    UIBarButtonItem *createButton = [[UIBarButtonItem alloc] initWithTitle:@"建群"
                                                                     style:UIBarButtonItemStyleBordered
                                                                    target:self
                                                                    action:@selector(createGroupTapped)];
    self.navigationItem.rightBarButtonItem = createButton;

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 44.0)];
    self.searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.searchBar.delegate = (id)self;
    self.searchBar.placeholder = @"搜索用户名 / 群名称";
    self.searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
    [self.view addSubview:self.searchBar];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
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
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [self applyTheme];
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
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    self.searchBar.frame = CGRectMake(0, 0, width, 44.0);
    self.tableView.frame = CGRectMake(0, 44.0, width, MAX(0.0, height - 44.0));
    self.emptyLabel.frame = CGRectMake(24.0, 44.0 + (height - 44.0) / 2.0 - 20.0, width - 48.0, 40.0);
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    self.emptyLabel.textColor = ZCMutedTextColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [self performSearchWithKeyword:searchBar.text];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    if (searchText.length == 0) {
        self.users = @[];
        self.groups = @[];
        self.hasSearched = NO;
        self.emptyLabel.hidden = YES;
        [self.tableView reloadData];
    }
}

- (void)performSearchWithKeyword:(NSString *)keyword {
    [self.searchBar resignFirstResponder];
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        ZCShowAlert(@"提示", @"请输入要搜索的用户名或群名称");
        return;
    }
    id<ZCChatService> service = [self service];
    if (!service) return;
    [ZCHUD showWithText:@"正在搜索…"];
    [service searchWithKeyword:trimmed completion:^(NSArray *users, NSArray *groups, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"搜索失败", error.localizedDescription ?: @"无法搜索");
            return;
        }
        self.users = users ?: @[];
        self.groups = groups ?: @[];
        self.hasSearched = YES;
        BOOL empty = (self.users.count == 0 && self.groups.count == 0);
        self.emptyLabel.text = @"未找到匹配的用户或群聊";
        self.emptyLabel.hidden = !empty;
        [self.tableView reloadData];
    }];
}

- (void)createGroupTapped {
    if (![self service]) return;
    UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"创建群聊"
                                                    message:@"请输入群名称"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"创建", nil];
    alert.alertViewStyle = UIAlertViewStylePlainTextInput;
    alert.tag = 401;
    [alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (alertView.tag != 401 || buttonIndex == alertView.cancelButtonIndex) {
        return;
    }
    NSString *name = [alertView textFieldAtIndex:0].text ?: @"";
    id<ZCChatService> service = [self service];
    [ZCHUD showWithText:@"正在创建群聊…"];
    [service createGroupWithName:name completion:^(ZCContact *group, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"创建失败", error.localizedDescription ?: @"无法创建群聊");
            return;
        }
        if (group) {
            ZCGroupInfoViewController *info = [[ZCGroupInfoViewController alloc] initWithGroup:group];
            [self.navigationController pushViewController:info animated:YES];
        }
    }];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [self.searchBar resignFirstResponder];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section == 0) return self.users.count > 0 ? 28.0 : 0.0;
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
    label.text = (section == 0) ? @"用户" : @"群聊";
    [view addSubview:label];
    return view;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)self.users.count : (NSInteger)self.groups.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCListCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCListCell"];
    }
    if (indexPath.section == 0) {
        ZCContact *user = (NSUInteger)indexPath.row < self.users.count ? self.users[(NSUInteger)indexPath.row] : nil;
        NSString *name = user.displayName.length > 0 ? user.displayName : user.username;
        [cell configureWithTitle:name
                        subtitle:user.username
                      avatarPath:user.avatarPath
                      avatarName:user.username
                       rightText:(user.isFriend ? @"已是好友" : @"添加")
                      rightColor:(user.isFriend ? ZCMutedTextColor() : ZCPrimaryBlueColor())
                     showChevron:YES
                     destructive:NO];
    } else {
        ZCContact *group = (NSUInteger)indexPath.row < self.groups.count ? self.groups[(NSUInteger)indexPath.row] : nil;
        NSString *subtitle = group.memberCount > 0 ? [NSString stringWithFormat:@"%ld 名成员", (long)group.memberCount] : @"群聊";
        [cell configureWithTitle:group.username
                        subtitle:subtitle
                      avatarPath:group.avatarPath
                      avatarName:group.username
                       rightText:(group.isMember ? @"已加入" : @"加入")
                      rightColor:(group.isMember ? ZCMutedTextColor() : ZCPrimaryBlueColor())
                     showChevron:YES
                     destructive:NO];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        if ((NSUInteger)indexPath.row >= self.users.count) return;
        ZCContact *user = self.users[(NSUInteger)indexPath.row];
        ZCFriendInfoViewController *info = [[ZCFriendInfoViewController alloc] initWithUserID:user.userID
                                                                                        name:user.username
                                                                                      avatar:user.avatarPath
                                                                                    isFriend:user.isFriend];
        [self.navigationController pushViewController:info animated:YES];
    } else {
        if (indexPath.section != 1 || (NSUInteger)indexPath.row >= self.groups.count) return;
        ZCContact *group = self.groups[(NSUInteger)indexPath.row];
        ZCGroupInfoViewController *info = [[ZCGroupInfoViewController alloc] initWithGroup:group];
        [self.navigationController pushViewController:info animated:YES];
    }
}

@end
