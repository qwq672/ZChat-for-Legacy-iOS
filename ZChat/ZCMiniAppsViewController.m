#import "ZCMiniAppsViewController.h"
#import "ZCMiniAppRunnerViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"

@interface ZCMiniAppsViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray *mineApps;
@property (nonatomic, strong) NSArray *allApps;
@property (nonatomic, assign) BOOL loading;
@end

@implementation ZCMiniAppsViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.hidesBottomBarWhenPushed = YES;
        self.mineApps = @[];
        self.allApps = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"小程序";
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                                              style:UIBarButtonItemStyleBordered
                                                                             target:self
                                                                             action:@selector(loadApps)];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [self applyTheme];
    [self loadApps];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.emptyLabel.frame = CGRectMake(24.0, self.view.bounds.size.height / 2.0 - 20.0,
                                       self.view.bounds.size.width - 48.0, 40.0);
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.emptyLabel.textColor = ZCMutedTextColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
}

- (void)loadApps {
    if (self.loading) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) {
        self.emptyLabel.text = @"当前未连接";
        self.emptyLabel.hidden = NO;
        return;
    }
    self.loading = YES;
    self.emptyLabel.hidden = YES;
    [ZCHUD showWithText:@"加载中…"];
    __weak ZCMiniAppsViewController *weakSelf = self;
    [service fetchMiniAppsWithCompletion:^(NSArray *mine, NSArray *all, NSError *error) {
        ZCMiniAppsViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.loading = NO;
        [ZCHUD hide];
        if (error) {
            strongSelf.emptyLabel.text = @"加载失败，点右上角重试";
            strongSelf.emptyLabel.hidden = NO;
            return;
        }
        strongSelf.mineApps = mine ?: @[];
        strongSelf.allApps = all ?: @[];
        BOOL empty = strongSelf.mineApps.count == 0 && strongSelf.allApps.count == 0;
        strongSelf.emptyLabel.text = @"还没有小程序";
        strongSelf.emptyLabel.hidden = !empty;
        [strongSelf.tableView reloadData];
    }];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    NSInteger sections = 0;
    if (self.mineApps.count > 0) sections += 1;
    if (self.allApps.count > 0) sections += 1;
    return MAX(sections, 1);
}

- (BOOL)isMineSection:(NSInteger)section {
    if (self.mineApps.count > 0) {
        return section == 0;
    }
    return NO;
}

- (NSArray *)appsForSection:(NSInteger)section {
    return [self isMineSection:section] ? self.mineApps : self.allApps;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self appsForSection:section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.mineApps.count == 0 && self.allApps.count == 0) return nil;
    return [self isMineSection:section] ? @"我的小程序" : @"全部小程序";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCMiniAppCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ZCMiniAppCell"];
        cell.backgroundColor = [UIColor clearColor];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    NSArray *apps = [self appsForSection:indexPath.section];
    NSDictionary *app = [apps[(NSUInteger)indexPath.row] isKindOfClass:[NSDictionary class]] ? apps[(NSUInteger)indexPath.row] : @{};
    NSString *name = ZCStringValue(app[@"name"]);
    NSString *intro = ZCStringValue(app[@"intro"]);
    BOOL isGame = [ZCStringValue(app[@"kind"]) isEqualToString:@"game"];
    cell.textLabel.text = name.length > 0 ? name : @"未命名";
    cell.textLabel.textColor = ZCTextColor();
    cell.textLabel.font = [UIFont systemFontOfSize:16.0];
    NSInteger views = [app[@"views"] integerValue];
    NSString *subtitle = intro.length > 0 ? intro : (isGame ? @"小游戏" : @"小程序");
    if (views > 0) {
        subtitle = [subtitle stringByAppendingFormat:@" · %ld 次打开", (long)views];
    }
    cell.detailTextLabel.text = subtitle;
    cell.detailTextLabel.textColor = ZCMutedTextColor();
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12.0];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray *apps = [self appsForSection:indexPath.section];
    NSDictionary *app = [apps[(NSUInteger)indexPath.row] isKindOfClass:[NSDictionary class]] ? apps[(NSUInteger)indexPath.row] : @{};
    if (ZCStringValue(app[@"rid"]).length == 0) {
        ZCShowAlert(@"无法打开", @"小程序数据不完整");
        return;
    }
    ZCMiniAppRunnerViewController *runner = [[ZCMiniAppRunnerViewController alloc] initWithAppInfo:app
                                                                                           isMine:[self isMineSection:indexPath.section]];
    [self.navigationController pushViewController:runner animated:YES];
}

@end
