#import "ZCNetworkSettingsViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCListCell.h"
#import "ZCHTTPClient.h"

@interface ZCNetworkSettingsViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *rows;
@property (nonatomic, strong) UILabel *footerLabel;
@end

@implementation ZCNetworkSettingsViewController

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
    self.title = @"网络设置";
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.rows = @[
        @{@"title": @"使用系统原生",
          @"subtitle": @"全部请求使用系统 TLS，速度更快、负担更低",
          @"mode": @(ZCSSLModeSystemNative)},
        @{@"title": @"使用 MbedTLS",
          @"subtitle": @"全部请求使用内置 MbedTLS 与内置根证书",
          @"mode": @(ZCSSLModeMbedTLS)},
        @{@"title": @"自动",
          @"subtitle": @"iOS 7 以下优先 MbedTLS，iOS 7+ 原生异常时回落",
          @"mode": @(ZCSSLModeAuto)},
        @{@"title": @"仅大文件/图片上传使用 MbedTLS",
          @"subtitle": @"普通请求原生；图片、巨博、小程序等大请求走 MbedTLS",
          @"mode": @(ZCSSLModeLargeUploadMbedTLS)}
    ];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.tableView.rowHeight = 68.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    UILabel *footer = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 8.0, MAX(120.0, self.view.bounds.size.width - 32.0), 104.0)];
    footer.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    footer.backgroundColor = [UIColor clearColor];
    footer.numberOfLines = 0;
    footer.font = [UIFont systemFontOfSize:12.0];
    footer.textColor = ZCMutedTextColor();
    footer.text = @"默认：仅大文件/图片上传使用 MbedTLS。\n图片消息、发巨博、打开小程序、小程序编辑以及其他大请求体会自动走 MbedTLS。\nWebSocket 连接仍使用系统 CFStream。";
    self.footerLabel = footer;
    UIView *footerView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, self.view.bounds.size.width, 120.0)];
    footerView.backgroundColor = [UIColor clearColor];
    [footerView addSubview:footer];
    self.tableView.tableFooterView = footerView;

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
    self.footerLabel.textColor = ZCMutedTextColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.rows.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return 28.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, tableView.bounds.size.width, 28.0)];
    view.backgroundColor = [UIColor clearColor];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 6.0, MAX(80.0, view.bounds.size.width - 32.0), 16.0)];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = ZCMutedTextColor();
    label.font = [UIFont systemFontOfSize:12.0];
    label.text = @"SSL 传输方式";
    [view addSubview:label];
    return view;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCNetworkSSLCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCNetworkSSLCell"];
    }
    NSDictionary *row = (NSUInteger)indexPath.row < self.rows.count ? self.rows[(NSUInteger)indexPath.row] : nil;
    ZCSSLMode mode = (ZCSSLMode)[row[@"mode"] integerValue];
    BOOL selected = (ZCGetSSLMode() == mode);
    [cell configureWithTitle:row[@"title"]
                    subtitle:row[@"subtitle"]
                  avatarPath:nil
                  avatarName:nil
                   rightText:selected ? @"✓" : @""
                  rightColor:ZCPrimaryBlueColor()
                 showChevron:NO
                 destructive:NO];
    cell.selectionStyle = UITableViewCellSelectionStyleGray;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ((NSUInteger)indexPath.row >= self.rows.count) {
        return;
    }
    NSDictionary *row = self.rows[(NSUInteger)indexPath.row];
    ZCSSLMode mode = (ZCSSLMode)[row[@"mode"] integerValue];
    ZCSetSSLMode(mode);
    [self.tableView reloadData];
    [ZCHUD showToastWithText:[NSString stringWithFormat:@"已切换：%@", ZCSSLModeTitle(mode)]];
}

@end
