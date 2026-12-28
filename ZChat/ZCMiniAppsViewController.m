#import "ZCMiniAppsViewController.h"
#import "ZCMiniAppRunnerViewController.h"
#import "ZCMiniAppEditViewController.h"
#import "ZCJuboShareViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCListCell.h"
#import "ZCLegacyTextInputAlertView.h"

@interface ZCMiniAppsViewController () <UITableViewDataSource, UITableViewDelegate, UIActionSheetDelegate, UIAlertViewDelegate>
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray *mineApps;
@property (nonatomic, strong) NSArray *allApps;
@property (nonatomic, strong) NSArray *favs;
@property (nonatomic, copy) NSArray *displayApps;
@property (nonatomic, assign) NSInteger selectedTab;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL pendingIsMine;
@property (nonatomic, copy) NSString *pendingRID;
@property (nonatomic, copy) NSString *pendingReportRID;
@end

@implementation ZCMiniAppsViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.hidesBottomBarWhenPushed = YES;
        self.mineApps = @[];
        self.allApps = @[];
        self.favs = @[];
        self.displayApps = @[];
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
        self.navigationItem.rightBarButtonItem = createButton;
    }

    self.tabControl = [[UISegmentedControl alloc] initWithItems:@[@"小程序", @"小游戏", @"我的", @"收藏"]];
    self.tabControl.selectedSegmentIndex = 0;
    [self.tabControl addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.tabControl];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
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
    self.emptyLabel.numberOfLines = 0;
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
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    self.tabControl.frame = CGRectMake(10.0, 8.0, width - 20.0, 30.0);
    self.tableView.frame = CGRectMake(0.0, 44.0, width, MAX(0.0, height - 44.0));
    self.emptyLabel.frame = CGRectMake(28.0, self.tableView.frame.origin.y + 80.0, width - 56.0, 80.0);
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.emptyLabel.textColor = ZCMutedTextColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
}

- (void)tabChanged {
    self.selectedTab = self.tabControl.selectedSegmentIndex;
    [self rebuildDisplayApps];
}

- (BOOL)isRIDFav:(NSString *)rid {
    for (id item in self.favs) {
        if ([ZCStringValue(item) isEqualToString:rid]) return YES;
    }
    return NO;
}

- (BOOL)isRIDMine:(NSString *)rid {
    for (NSDictionary *app in self.mineApps) {
        if ([app isKindOfClass:[NSDictionary class]] && [ZCStringValue(app[@"rid"]) isEqualToString:rid]) return YES;
    }
    return NO;
}

- (void)rebuildDisplayApps {
    NSMutableArray *out = [NSMutableArray array];
    if (self.selectedTab == 2) {
        [out addObjectsFromArray:self.mineApps];
    } else if (self.selectedTab == 3) {
        for (id rawFav in self.favs) {
            NSString *rid = ZCStringValue(rawFav);
            for (NSDictionary *app in [self.allApps arrayByAddingObjectsFromArray:self.mineApps]) {
                if ([app isKindOfClass:[NSDictionary class]] && [ZCStringValue(app[@"rid"]) isEqualToString:rid]) {
                    [out addObject:app];
                    break;
                }
            }
        }
    } else {
        NSString *wantKind = self.selectedTab == 1 ? @"game" : @"app";
        for (NSDictionary *app in self.allApps) {
            if (![app isKindOfClass:[NSDictionary class]]) continue;
            BOOL isGame = [ZCStringValue(app[@"kind"]) isEqualToString:@"game"];
            if ((isGame && [wantKind isEqualToString:@"game"]) || (!isGame && [wantKind isEqualToString:@"app"])) {
                [out addObject:app];
            }
        }
    }
    self.displayApps = [out copy];
    if (self.displayApps.count == 0 && !self.loading) {
        NSArray *tips = @[@"还没有小程序", @"还没有小游戏", @"你还没有发布小程序", @"还没有收藏：长按小程序或点右上角「更多」收藏"];
        NSInteger tipIndex = self.selectedTab;
        if (tipIndex < 0 || (NSUInteger)tipIndex >= tips.count) tipIndex = 0;
        self.emptyLabel.text = tips[(NSUInteger)tipIndex];
        self.emptyLabel.hidden = NO;
    } else {
        self.emptyLabel.hidden = YES;
    }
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
    [service fetchMiniAppsWithFavsCompletion:^(NSArray *mine, NSArray *all, NSArray *favs, NSError *error) {
        ZCMiniAppsViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        strongSelf.loading = NO;
        [ZCHUD hide];
        if (error) {
            strongSelf.emptyLabel.text = @"加载失败，点右上角刷新重试";
            strongSelf.emptyLabel.hidden = NO;
            return;
        }
        strongSelf.mineApps = mine ?: @[];
        strongSelf.allApps = all ?: @[];
        strongSelf.favs = favs ?: @[];
        [strongSelf rebuildDisplayApps];
    }];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.displayApps.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCMiniAppCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ZCMiniAppCell"];
    }
    if ((NSUInteger)indexPath.row >= self.displayApps.count) return cell;
    NSDictionary *app = (NSDictionary *)[self.displayApps objectAtIndex:(NSUInteger)indexPath.row];
    if (![app isKindOfClass:[NSDictionary class]]) return cell;
    NSString *rid = ZCStringValue(app[@"rid"]);
    BOOL isFav = [self isRIDFav:rid];
    NSString *name = ZCStringValue(app[@"name"]);
    if (name.length == 0) name = @"未命名";
    NSString *intro = ZCStringValue(app[@"intro"]);
    BOOL isGame = [ZCStringValue(app[@"kind"]) isEqualToString:@"game"];
    NSInteger views = [app[@"views"] integerValue];
    NSString *kindText = isGame ? @"小游戏" : @"小程序";
    NSString *subtitle = intro.length > 0 ? intro : kindText;
    if (views > 0) subtitle = [subtitle stringByAppendingFormat:@" · %ld 次打开", (long)views];
    NSString *icon = ZCStringValue(app[@"logo"] ?: app[@"icon"] ?: app[@"icon_url"] ?: app[@"avatar"]);
    [cell configureWithTitle:name
                    subtitle:subtitle
                  avatarPath:icon
                  avatarName:name
                   rightText:isFav ? @"★" : kindText
                  rightColor:isFav ? [UIColor colorWithRed:0.95 green:0.62 blue:0.12 alpha:1.0] : ZCMutedTextColor()
                 showChevron:YES
                 destructive:NO];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ((NSUInteger)indexPath.row >= self.displayApps.count) return;
    NSDictionary *app = [self.displayApps objectAtIndex:(NSUInteger)indexPath.row];
    [self openApp:app];
}

- (void)openApp:(NSDictionary *)app {
    NSString *rid = ZCStringValue(app[@"rid"]);
    if (rid.length == 0) {
        ZCShowAlert(@"无法打开", @"小程序数据不完整");
        return;
    }
    ZCMiniAppRunnerViewController *runner = [[ZCMiniAppRunnerViewController alloc] initWithAppInfo:app
                                                                                           isMine:[self isRIDMine:rid]];
    [self.navigationController pushViewController:runner animated:YES];
}

- (void)createTapped {
    ZCMiniAppEditViewController *editor = [[ZCMiniAppEditViewController alloc] initWithAppInfo:nil];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    editor.onSaved = ^{
        [[weakSelf object] loadApps];
    };
    [self.navigationController pushViewController:editor animated:YES];
}

#pragma mark - 收藏 / 分享 / 长按菜单

- (void)toggleFavoriteForApp:(NSDictionary *)app {
    NSString *rid = ZCStringValue(app[@"rid"]);
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service || rid.length == 0) return;
    BOOL target = ![self isRIDFav:rid];
    [ZCHUD showWithText:target ? @"收藏中…" : @"取消中…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service setMiniAppFavoriteWithRID:rid fav:target completion:^(NSArray *favs, NSError *error) {
        ZCMiniAppsViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"操作失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        if (favs) {
            strongSelf.favs = favs;
        } else {
            NSMutableArray *m = [strongSelf.favs mutableCopy] ?: [NSMutableArray array];
            if (target) [m insertObject:rid atIndex:0];
            else [m removeObject:rid];
            strongSelf.favs = m;
        }
        [strongSelf rebuildDisplayApps];
        [ZCHUD showToastWithText:target ? @"已收藏" : @"已取消收藏"];
    }];
}

- (void)shareApp:(NSDictionary *)app {
    NSString *json = ZCMiniAppCardJSONForApp(app);
    if (json.length == 0) {
        ZCShowAlert(@"无法分享", @"小程序数据不完整");
        return;
    }
    ZCJuboShareViewController *share = [[ZCJuboShareViewController alloc] initWithCardJSON:json title:@"分享小程序"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:share];
    ZCApplyNavigationBarAppearance(nav.navigationBar);
    ZCPresentModalController(self, nav, YES);
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    CGPoint point = [gesture locationInView:self.tableView];
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:point];
    if (!indexPath || (NSUInteger)indexPath.row >= self.displayApps.count) return;
    NSDictionary *app = [self.displayApps objectAtIndex:(NSUInteger)indexPath.row];
    NSString *rid = ZCStringValue(app[@"rid"]);
    self.pendingRID = rid;
    self.pendingIsMine = [self isRIDMine:rid];

    BOOL isFav = [self isRIDFav:rid];
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:ZCStringValue(app[@"name"]) delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil otherButtonTitles:nil];
    [sheet addButtonWithTitle:isFav ? @"取消收藏" : @"收藏"];
    [sheet addButtonWithTitle:@"分享小程序"];
    if (self.pendingIsMine) [sheet addButtonWithTitle:@"编辑"];
    [sheet addButtonWithTitle:@"复制链接"];
    if (self.pendingIsMine) {
        [sheet addButtonWithTitle:@"删除"];
        sheet.destructiveButtonIndex = sheet.numberOfButtons - 1;
    } else {
        [sheet addButtonWithTitle:@"举报"];
        sheet.destructiveButtonIndex = sheet.numberOfButtons - 1;
    }
    ZCShowActionSheet(sheet, self.view);
}

- (NSDictionary *)appForRID:(NSString *)rid {
    if (rid.length == 0) return nil;
    for (NSDictionary *app in self.displayApps) {
        if ([app isKindOfClass:[NSDictionary class]] && [ZCStringValue(app[@"rid"]) isEqualToString:rid]) return app;
    }
    return nil;
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == actionSheet.cancelButtonIndex || buttonIndex < 0) return;
    NSString *title = [actionSheet buttonTitleAtIndex:buttonIndex];
    NSString *rid = self.pendingRID;
    BOOL mine = self.pendingIsMine;
    NSDictionary *app = [self appForRID:rid];
    if (!app) return;

    if ([title isEqualToString:@"收藏"] || [title isEqualToString:@"取消收藏"]) {
        [self toggleFavoriteForApp:app];
    } else if ([title isEqualToString:@"分享小程序"]) {
        [self shareApp:app];
    } else if ([title isEqualToString:@"复制链接"]) {
        [UIPasteboard generalPasteboard].string = [NSString stringWithFormat:@"https://appdoge.cn/mini/%@", rid];
        [ZCHUD showToastWithText:@"链接已复制"];
    } else if ([title isEqualToString:@"编辑"] && mine) {
        ZCMiniAppEditViewController *editor = [[ZCMiniAppEditViewController alloc] initWithAppInfo:app];
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        editor.onSaved = ^{
            [[weakSelf object] loadApps];
        };
        [self.navigationController pushViewController:editor animated:YES];
    } else if ([title isEqualToString:@"删除"] && mine) {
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
