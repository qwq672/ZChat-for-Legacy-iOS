#import "ZCMiniAppsViewController.h"
#import "ZCMiniAppRunnerViewController.h"
#import "ZCMiniAppEditViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCListCell.h"
#import "ZCLegacyTextInputAlertView.h"

@interface ZCMiniAppsViewController () <UITableViewDataSource, UITableViewDelegate, UIActionSheetDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray *mineApps;
@property (nonatomic, strong) NSArray *allApps;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, strong) NSIndexPath *pendingActionIndexPath;
@property (nonatomic, copy) NSString *pendingReportRID;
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

    UIBarButtonItem *refreshButton = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                                      style:UIBarButtonItemStyleBordered
                                                                     target:self
                                                                     action:@selector(loadApps)];
    UIBarButtonItem *createButton = [[UIBarButtonItem alloc] initWithTitle:@"新建"
                                                                     style:UIBarButtonItemStyleBordered
                                                                    target:self
                                                                    action:@selector(createTapped)];
    if ([self.navigationItem respondsToSelector:@selector(setRightBarButtonItems:)]) {
        self.navigationItem.rightBarButtonItems = @[createButton, refreshButton];
    } else {
        UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 100.0, 32.0)];
        UIButton *createButtonView = [UIButton buttonWithType:UIButtonTypeCustom];
        createButtonView.frame = CGRectMake(0.0, 0.0, 46.0, 32.0);
        createButtonView.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
        [createButtonView setTitle:@"新建" forState:UIControlStateNormal];
        [createButtonView setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [createButtonView addTarget:self action:@selector(createTapped) forControlEvents:UIControlEventTouchUpInside];
        [container addSubview:createButtonView];
        UIButton *refreshButtonView = [UIButton buttonWithType:UIButtonTypeCustom];
        refreshButtonView.frame = CGRectMake(54.0, 0.0, 46.0, 32.0);
        refreshButtonView.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
        [refreshButtonView setTitle:@"刷新" forState:UIControlStateNormal];
        [refreshButtonView setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [refreshButtonView addTarget:self action:@selector(loadApps) forControlEvents:UIControlEventTouchUpInside];
        [container addSubview:refreshButtonView];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:container];
    }

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.tableView.rowHeight = 64.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.5;
    [self.tableView addGestureRecognizer:longPress];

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
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service fetchMiniAppsWithCompletion:^(NSArray *mine, NSArray *all, NSError *error) {
        ZCMiniAppsViewController *strongSelf = [weakSelf object];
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
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCMiniAppCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ZCMiniAppCell"];
    }
    NSArray *apps = [self appsForSection:indexPath.section];
    NSDictionary *app = [apps[(NSUInteger)indexPath.row] isKindOfClass:[NSDictionary class]] ? apps[(NSUInteger)indexPath.row] : @{};
    NSString *name = ZCStringValue(app[@"name"]);
    if (name.length == 0) name = @"未命名";
    NSString *intro = ZCStringValue(app[@"intro"]);
    BOOL isGame = [ZCStringValue(app[@"kind"]) isEqualToString:@"game"];
    NSInteger views = [app[@"views"] integerValue];
    NSString *subtitle = intro.length > 0 ? intro : (isGame ? @"小游戏" : @"小程序");
    if (views > 0) {
        subtitle = [subtitle stringByAppendingFormat:@" · %ld 次打开", (long)views];
    }
    NSString *icon = ZCStringValue(app[@"icon"] ?: app[@"icon_url"] ?: app[@"avatar"]);
    if ([icon hasPrefix:@"/"]) {
        icon = [@"https://appdoge.cn" stringByAppendingString:icon];
    }
    [cell configureWithTitle:name
                    subtitle:subtitle
                  avatarPath:icon
                  avatarName:name
                   rightText:nil
                  rightColor:nil
                 showChevron:YES
                 destructive:NO];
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

#pragma mark - 长按菜单与新建

- (void)createTapped {
    ZCMiniAppEditViewController *editor = [[ZCMiniAppEditViewController alloc] initWithAppInfo:nil];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    editor.onSaved = ^{
        [[weakSelf object] loadApps];
    };
    [self.navigationController pushViewController:editor animated:YES];
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    CGPoint point = [gesture locationInView:self.tableView];
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:point];
    if (!indexPath) return;
    self.pendingActionIndexPath = indexPath;

    BOOL mine = [self isMineSection:indexPath.section];
    UIActionSheet *sheet = [[UIActionSheet alloc] init];
    sheet.delegate = self;
    if (mine) {
        [sheet addButtonWithTitle:@"编辑"];
    }
    [sheet addButtonWithTitle:@"复制链接"];
    if (mine) {
        [sheet addButtonWithTitle:@"删除"];
        sheet.destructiveButtonIndex = sheet.numberOfButtons - 1;
    } else {
        [sheet addButtonWithTitle:@"举报"];
        sheet.destructiveButtonIndex = sheet.numberOfButtons - 1;
    }
    [sheet addButtonWithTitle:@"取消"];
    sheet.cancelButtonIndex = sheet.numberOfButtons - 1;
    ZCShowActionSheet(sheet, self.view);
}

- (NSDictionary *)pendingActionApp {
    if (!self.pendingActionIndexPath) return nil;
    NSArray *apps = [self appsForSection:self.pendingActionIndexPath.section];
    if ((NSUInteger)self.pendingActionIndexPath.row >= apps.count) return nil;
    NSDictionary *app = apps[(NSUInteger)self.pendingActionIndexPath.row];
    return [app isKindOfClass:[NSDictionary class]] ? app : nil;
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == actionSheet.cancelButtonIndex) {
        self.pendingActionIndexPath = nil;
        return;
    }
    NSString *title = [actionSheet buttonTitleAtIndex:buttonIndex];
    NSDictionary *app = [self pendingActionApp];
    self.pendingActionIndexPath = nil;
    if (!app) return;
    NSString *rid = ZCStringValue(app[@"rid"]);

    if ([title isEqualToString:@"复制链接"]) {
        if (rid.length == 0) return;
        [UIPasteboard generalPasteboard].string = [NSString stringWithFormat:@"https://appdoge.cn/mini/%@", rid];
        [ZCHUD showToastWithText:@"链接已复制"];
    } else if ([title isEqualToString:@"编辑"]) {
        ZCMiniAppEditViewController *editor = [[ZCMiniAppEditViewController alloc] initWithAppInfo:app];
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        editor.onSaved = ^{
            [[weakSelf object] loadApps];
        };
        [self.navigationController pushViewController:editor animated:YES];
    } else if ([title isEqualToString:@"删除"]) {
        NSString *appID = ZCStringValue(app[@"id"]);
        id<ZCChatService> service = [ZCChatClient sharedClient].service;
        if (!service || appID.length == 0) {
            ZCShowAlert(@"删除失败", @"小程序数据不完整");
            return;
        }
        [ZCHUD showWithText:@"删除中…"];
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        [service deleteMiniAppWithID:appID completion:^(NSError *error) {
            ZCMiniAppsViewController *strongSelf = [weakSelf object];
            if (!strongSelf) return;
            if (error) {
                [ZCHUD hide];
                ZCShowAlert(@"删除失败", error.localizedDescription ?: @"请稍后重试");
                return;
            }
            [ZCHUD showToastWithText:@"已删除"];
            [strongSelf loadApps];
        }];
    } else if ([title isEqualToString:@"举报"]) {
        UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"举报小程序"
                                                        message:@"可填写举报理由（选填）"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                              otherButtonTitles:@"提交", nil];
        alert.alertViewStyle = UIAlertViewStylePlainTextInput;
        self.pendingReportRID = rid;
        [alert show];
    }
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == alertView.cancelButtonIndex) return;
    NSString *rid = self.pendingReportRID;
    self.pendingReportRID = nil;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service || rid.length == 0) return;
    NSString *reason = [[alertView textFieldAtIndex:0] text];
    [ZCHUD showWithText:@"提交中…"];
    [service reportMiniAppWithRID:rid reason:reason completion:^(NSError *error) {
        if (error) {
            [ZCHUD hide];
            ZCShowAlert(@"举报失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        [ZCHUD showToastWithText:@"举报已提交"];
    }];
}

@end
