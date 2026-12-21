#import "ZCPointsViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCLegacyTextInputAlertView.h"

@interface ZCPointsViewController () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *balanceLabel;
@property (nonatomic, strong) UIButton *checkinButton;
@property (nonatomic, strong) NSArray *historyItems;
@property (nonatomic, assign) BOOL checkingIn;
@end

@implementation ZCPointsViewController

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
    self.title = @"Z积分";
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.historyItems = @[];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    [self setupHeaderView];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [self applyTheme];
    [self loadHistory];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.balanceLabel.textColor = ZCTextColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
}

#pragma mark - Header（余额 + 签到）

- (void)setupHeaderView {
    CGFloat width = self.view.bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 128.0)];
    header.backgroundColor = [UIColor clearColor];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    self.balanceLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 18.0, width - 32.0, 40.0)];
    self.balanceLabel.backgroundColor = [UIColor clearColor];
    self.balanceLabel.font = [UIFont boldSystemFontOfSize:34.0];
    self.balanceLabel.textAlignment = NSTextAlignmentCenter;
    self.balanceLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:self.balanceLabel];

    UILabel *caption = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 58.0, width - 32.0, 16.0)];
    caption.backgroundColor = [UIColor clearColor];
    caption.textColor = ZCMutedTextColor();
    caption.font = [UIFont systemFontOfSize:12.0];
    caption.textAlignment = NSTextAlignmentCenter;
    caption.text = @"当前余额";
    caption.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:caption];

    self.checkinButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.checkinButton.frame = CGRectMake((width - 200.0) / 2.0, 82.0, 200.0, 36.0);
    self.checkinButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    self.checkinButton.layer.cornerRadius = 6.0;
    self.checkinButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
    [self.checkinButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.checkinButton addTarget:self action:@selector(checkinTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:self.checkinButton];

    self.tableView.tableHeaderView = header;
    [self refreshHeader];
}

- (void)refreshHeader {
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    self.balanceLabel.text = [NSString stringWithFormat:@"%ld", (long)service.zPointsBalance];

    BOOL done = service.checkinToday;
    NSInteger streak = service.checkinStreak;
    NSInteger gain = service.checkinGain;
    if (done) {
        [self.checkinButton setTitle:[NSString stringWithFormat:@"已签到 · 连续 %ld 天", (long)streak] forState:UIControlStateNormal];
    } else {
        [self.checkinButton setTitle:[NSString stringWithFormat:@"签到 +%ld", (long)(gain > 0 ? gain : 5)] forState:UIControlStateNormal];
    }
    self.checkinButton.enabled = !done && !self.checkingIn;
    self.checkinButton.alpha = self.checkinButton.enabled ? 1.0 : 0.55;

    if (ZCIsFlatStyle()) {
        self.checkinButton.backgroundColor = done ? ZCMutedTextColor() : ZCPrimaryBlueColor();
    } else {
        // iOS 5/6：玻璃质感渐变按钮，已签到换暗色
        BOOL dark = ZCIsDarkModeEnabled();
        unsigned int base = done ? (dark ? 0x4A4A4E : 0x9A9AA0) : (dark ? 0x4A9BFF : 0x2E7CF6);
        UIImage *bg = ZCGlossyGradientImage(ZCShadedHex(base, 30), ZCShadedHex(base, -22), 36.0);
        [self.checkinButton setBackgroundImage:bg forState:UIControlStateNormal];
        self.checkinButton.layer.borderWidth = 0.5;
        self.checkinButton.layer.borderColor = ZCColorFromHex(ZCShadedHex(base, -46)).CGColor;
        self.checkinButton.layer.masksToBounds = YES;
    }
}

#pragma mark - 数据

- (void)loadHistory {
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service fetchPointHistoryWithCompletion:^(NSArray *items, NSError *error) {
        ZCPointsViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        if (!error && items) {
            strongSelf.historyItems = items;
            [strongSelf.tableView reloadData];
        }
    }];
}

- (void)checkinTapped {
    if (self.checkingIn) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    self.checkingIn = YES;
    self.checkinButton.enabled = NO;
    [ZCHUD showWithText:@"签到中…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service checkinWithCompletion:^(NSInteger gain, NSInteger streak, NSError *error) {
        ZCPointsViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        strongSelf.checkingIn = NO;
        if (error) {
            [ZCHUD hide];
            ZCShowAlert(@"签到失败", error.localizedDescription ?: @"请稍后重试");
            [strongSelf refreshHeader];
            return;
        }
        [ZCHUD showToastWithText:[NSString stringWithFormat:@"签到成功，Z积分 +%ld", (long)gain]];
        [strongSelf refreshHeader];
        [strongSelf loadHistory];
    }];
}

- (void)redeemTapped {
    UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"兑换码"
                                                    message:@"输入范例：Z10-9MPGT-3V66T-373"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"兑换", nil];
    alert.alertViewStyle = UIAlertViewStylePlainTextInput;
    [alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == alertView.cancelButtonIndex) return;
    NSString *code = [[alertView textFieldAtIndex:0] text];
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    [ZCHUD showWithText:@"兑换中…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service redeemCode:code completion:^(NSInteger credit, NSError *error) {
        ZCPointsViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        if (error) {
            [ZCHUD hide];
            ZCShowAlert(@"兑换失败", error.localizedDescription ?: @"请检查兑换码");
            return;
        }
        [ZCHUD showToastWithText:[NSString stringWithFormat:@"兑换成功，Z积分 +%ld", (long)credit]];
        [strongSelf refreshHeader];
        [strongSelf loadHistory];
    }];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1; // 兑换码
    return (NSInteger)self.historyItems.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? nil : @"积分记录";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCPointsActionCell"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCPointsActionCell"];
            cell.backgroundColor = [UIColor clearColor];
        }
        cell.textLabel.text = @"兑换码";
        cell.textLabel.textColor = ZCTextColor();
        cell.textLabel.font = [UIFont systemFontOfSize:16.0];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCPointsHistoryCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"ZCPointsHistoryCell"];
        cell.backgroundColor = [UIColor clearColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    NSDictionary *item = [self.historyItems[(NSUInteger)indexPath.row] isKindOfClass:[NSDictionary class]]
                             ? self.historyItems[(NSUInteger)indexPath.row] : @{};
    NSString *reason = ZCStringValue(item[@"reason"]);
    cell.textLabel.text = reason.length > 0 ? reason : @"Z积分变动";
    cell.textLabel.textColor = ZCTextColor();
    cell.textLabel.font = [UIFont systemFontOfSize:15.0];
    NSInteger delta = [item[@"delta"] integerValue];
    cell.detailTextLabel.text = delta > 0 ? [NSString stringWithFormat:@"+%ld", (long)delta]
                                          : [NSString stringWithFormat:@"%ld", (long)delta];
    cell.detailTextLabel.textColor = delta > 0 ? ZCOnlineGreenColor() : ZCWarningRedColor();
    cell.detailTextLabel.font = [UIFont boldSystemFontOfSize:15.0];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        [self redeemTapped];
    }
}

@end
