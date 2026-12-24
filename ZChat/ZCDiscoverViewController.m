#import "ZCDiscoverViewController.h"
#import "ZCQQTheme.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCContact.h"
#import "ZCListCell.h"
#import "ZCGroupInfoViewController.h"
#import "ZCJuboViewController.h"
#import "ZCMiniAppsViewController.h"
#import "ZCWebPageViewController.h"

@interface ZCDiscoverGroupsViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray *groups;
@end

@implementation ZCDiscoverGroupsViewController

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
    self.title = @"发现群聊";
    self.groups = @[];
    UIBarButtonItem *refresh = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                                style:UIBarButtonItemStyleBordered
                                                               target:self
                                                               action:@selector(loadGroups)];
    self.navigationItem.rightBarButtonItem = refresh;

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.rowHeight = 60.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.text = @"暂无可发现的群聊";
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [self applyTheme];
    [self loadGroups];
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
    ZCQQApplySkinBackgroundToTableView(self.tableView);
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
}

- (void)loadGroups {
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    [service fetchDiscoverGroupsWithCompletion:^(NSArray *groups, NSError *error) {
        if (error) {
            ZCShowAlert(@"加载失败", error.localizedDescription ?: @"无法获取群聊列表");
            return;
        }
        self.groups = groups ?: @[];
        self.emptyLabel.hidden = self.groups.count > 0;
        [self.tableView reloadData];
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.groups.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCListCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCListCell"];
    }
    ZCContact *group = (NSUInteger)indexPath.row < self.groups.count ? self.groups[(NSUInteger)indexPath.row] : nil;
    NSString *subtitle = group.memberCount > 0 ? [NSString stringWithFormat:@"%ld 名成员", (long)group.memberCount] : @"群聊";
    [cell configureWithTitle:group.username
                    subtitle:subtitle
                  avatarPath:group.avatarPath
                  avatarName:group.username
                   rightText:(group.isMember ? @"已加入" : @"申请加入")
                  rightColor:(group.isMember ? ZCMutedTextColor() : ZCPrimaryBlueColor())
                 showChevron:YES
                 destructive:NO];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ((NSUInteger)indexPath.row >= self.groups.count) return;
    ZCContact *group = self.groups[(NSUInteger)indexPath.row];
    ZCGroupInfoViewController *info = [[ZCGroupInfoViewController alloc] initWithGroup:group];
    [self.navigationController pushViewController:info animated:YES];
}

@end

@interface ZCDiscoverSitesViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray *sites;
@end

@implementation ZCDiscoverSitesViewController
- (instancetype)init {
    self = [super init];
    if (self) self.hidesBottomBarWhenPushed = YES;
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"发现站点";
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.rowHeight = 50.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];
    self.emptyLabel = [[UILabel alloc] initWithFrame:self.view.bounds];
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.text = @"暂无网站";
    self.emptyLabel.userInteractionEnabled = NO;
    [self.view addSubview:self.emptyLabel];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    NSArray *sites = [ZCChatClient sharedClient].service.discoverSites;
    self.sites = [sites isKindOfClass:[NSArray class]] ? sites : @[];
    self.emptyLabel.hidden = self.sites.count > 0;
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.sites.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *key = @"ZCDiscoverSiteCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:key];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:key];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    NSDictionary *site = (NSUInteger)indexPath.row < self.sites.count ? self.sites[(NSUInteger)indexPath.row] : nil;
    cell.textLabel.text = site[@"title"];
    cell.textLabel.textColor = ZCTextColor();
    cell.textLabel.font = [UIFont systemFontOfSize:16.0];
    ZCQQApplyCellAppearance(cell);
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ((NSUInteger)indexPath.row >= self.sites.count) return;
    NSDictionary *site = self.sites[(NSUInteger)indexPath.row];
    ZCWebPageViewController *web = [[ZCWebPageViewController alloc] initWithTitle:site[@"title"] URLString:site[@"url"]];
    [self.navigationController pushViewController:web animated:YES];
}
@end

@interface ZCDiscoverViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *rows;
@end

@implementation ZCDiscoverViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"发现";
    self.rows = @[
        @{@"title": @"发现群聊", @"right": @"", @"chevron": @YES, @"action": @"groups"},
        @{@"title": @"巨博", @"right": @"", @"chevron": @YES, @"action": @"jubo"},
        @{@"title": @"小程序", @"right": @"", @"chevron": @YES, @"action": @"miniapp"},
        @{@"title": @"发现站点", @"right": @"", @"chevron": @YES, @"action": @"sites"}
    ];
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.rowHeight = 50.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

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

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    ZCQQApplySkinBackgroundToTableView(self.tableView);
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    ZCApplyTabBarAppearance(self.tabBarController.tabBar);
    [self.tableView reloadData];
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
    NSString *right = row[@"right"];
    if ([row[@"action"] isEqualToString:@"sites"]) {
        NSUInteger count = [ZCChatClient sharedClient].service.discoverSites.count;
        right = count > 0 ? [NSString stringWithFormat:@"%lu 个", (unsigned long)count] : @"";
    }
    [cell configureWithTitle:row[@"title"]
                    subtitle:nil
                  avatarPath:nil
                  avatarName:nil
                   rightText:right
                  rightColor:ZCMutedTextColor()
                 showChevron:chevron
                 destructive:NO];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ((NSUInteger)indexPath.row >= self.rows.count) return;
    NSDictionary *row = self.rows[(NSUInteger)indexPath.row];
    NSString *action = row[@"action"];
    if ([action isEqualToString:@"groups"]) {
        ZCDiscoverGroupsViewController *groups = [[ZCDiscoverGroupsViewController alloc] init];
        [self.navigationController pushViewController:groups animated:YES];
    } else if ([action isEqualToString:@"jubo"]) {
        ZCJuboViewController *jubo = [[ZCJuboViewController alloc] init];
        [self.navigationController pushViewController:jubo animated:YES];
    } else if ([action isEqualToString:@"miniapp"]) {
        ZCMiniAppsViewController *miniApps = [[ZCMiniAppsViewController alloc] init];
        [self.navigationController pushViewController:miniApps animated:YES];
    } else if ([action isEqualToString:@"sites"]) {
        ZCDiscoverSitesViewController *sites = [[ZCDiscoverSitesViewController alloc] init];
        [self.navigationController pushViewController:sites animated:YES];
    } else {
        ZCShowAlert(@"敬请期待", [NSString stringWithFormat:@"%@功能将在后续版本支持", row[@"title"]]);
    }
}

@end
