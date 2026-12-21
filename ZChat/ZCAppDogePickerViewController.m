#import "ZCAppDogePickerViewController.h"
#import "ZCChatClient.h"
#import "ZCImageLoader.h"
#import "ZCUI.h"
#import "ZCUtil.h"

@interface ZCAppDogePickerViewController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, copy) NSString *peerID;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray *apps;
@property (nonatomic, strong) NSIndexPath *selectedIndexPath;
@property (nonatomic, strong) UIBarButtonItem *sendItem;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL sending;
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

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
    self.searchBar.placeholder = @"搜索软件";
    self.searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchBar.delegate = self;
    [self.view addSubview:self.searchBar];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 64.0;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = ZCSeparatorColor();
    [self.view addSubview:self.tableView];

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    [self.view addSubview:self.emptyLabel];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification object:nil];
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
    self.searchBar.frame = CGRectMake(0.0, 0.0, width, 44.0);
    self.tableView.frame = CGRectMake(0.0, 44.0, width, MAX(0.0, height - 44.0));
    self.emptyLabel.frame = CGRectMake(24.0, 92.0, width - 48.0, 70.0);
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
    id<ZCChatService> service = [self service];
    if (!service) {
        self.emptyLabel.text = @"当前未连接";
        self.emptyLabel.hidden = NO;
        return;
    }
    self.loading = YES;
    self.emptyLabel.hidden = NO;
    self.emptyLabel.text = @"正在加载软件列表…";
    NSString *keyword = self.searchBar.text ?: @"";
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service fetchAppDogeAppsWithKeyword:keyword completion:^(NSArray *apps, NSError *error) {
        ZCAppDogePickerViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        strongSelf.loading = NO;
        strongSelf.apps = apps ?: @[];
        strongSelf.selectedIndexPath = nil;
        strongSelf.sendItem.enabled = NO;
        strongSelf.emptyLabel.text = error ? (error.localizedDescription ?: @"加载失败") : (apps.count == 0 ? @"没有找到相关软件" : @"");
        strongSelf.emptyLabel.hidden = !error && apps.count > 0;
        [strongSelf.tableView reloadData];
    }];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    [self loadApps];
}

- (void)sendSelectedApp {
    if (self.sending || !self.selectedIndexPath || self.selectedIndexPath.row >= (NSInteger)self.apps.count) return;
    NSDictionary *app = self.apps[(NSUInteger)self.selectedIndexPath.row];
    self.sending = YES;
    self.sendItem.enabled = NO;
    [ZCHUD showWithText:@"正在发送软件卡片…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [[self service] sendAppDogeApp:app toPeer:self.peerID completion:^(ZCMessage *message, NSError *error) {
        ZCAppDogePickerViewController *strongSelf = [weakSelf object];
        [ZCHUD hide];
        if (!strongSelf) return;
        strongSelf.sending = NO;
        strongSelf.sendItem.enabled = YES;
        if (error) {
            ZCShowAlert(@"发送失败", error.localizedDescription ?: @"软件卡片未能发送");
            return;
        }
        [ZCHUD showToastWithText:@"已发送"];
        [strongSelf.navigationController popViewControllerAnimated:YES];
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.apps.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCAppDogeAppCell"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ZCAppDogeAppCell"];
    NSDictionary *app = self.apps[(NSUInteger)indexPath.row];
    cell.textLabel.text = ZCStringValue(app[@"name"]);
    cell.textLabel.textColor = ZCTextColor();
    cell.textLabel.font = [UIFont boldSystemFontOfSize:16.0];
    NSString *version = ZCStringValue(app[@"version"]);
    NSString *size = ZCStringValue(app[@"size_text"]);
    NSMutableArray *meta = [NSMutableArray array];
    if (version.length > 0) [meta addObject:[@"v" stringByAppendingString:version]];
    if (size.length > 0) [meta addObject:size];
    [meta addObject:[NSString stringWithFormat:@"%ld 次下载", (long)MAX(0, [app[@"downloads"] integerValue])]];
    cell.detailTextLabel.text = [meta componentsJoinedByString:@" · "];
    cell.detailTextLabel.textColor = ZCMutedTextColor();
    cell.imageView.image = nil;
    cell.accessoryType = [indexPath isEqual:self.selectedIndexPath] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    NSString *icon = ZCStringValue(app[@"icon_url"]);
    if (icon.length > 0) {
        [[ZCImageLoader sharedLoader] loadImageForContent:icon maxPixelSize:96.0 completion:^(UIImage *image) {
            if (!image || indexPath.row >= (NSInteger)self.apps.count) return;
            NSDictionary *current = self.apps[(NSUInteger)indexPath.row];
            if (![ZCStringValue(current[@"icon_url"]) isEqualToString:icon]) return;
            UITableViewCell *visible = [self.tableView cellForRowAtIndexPath:indexPath];
            visible.imageView.image = image;
            [visible setNeedsLayout];
        }];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSIndexPath *old = self.selectedIndexPath;
    self.selectedIndexPath = indexPath;
    self.sendItem.enabled = YES;
    if (old) [tableView reloadRowsAtIndexPaths:@[old] withRowAnimation:UITableViewRowAnimationNone];
    [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

@end
