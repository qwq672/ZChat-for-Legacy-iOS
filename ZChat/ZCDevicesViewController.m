#import "ZCDevicesViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCChatService.h"
#import "ZCListCell.h"
#import "ZCLegacyTextInputAlertView.h"

static const NSInteger kZCDevicesAlertKick = 301;

static BOOL ZCDeviceIsCurrent(NSDictionary *device) {
    id value = device[@"is_current"];
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value boolValue];
    }
    NSString *string = [[ZCStringValue(value) lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [string isEqualToString:@"1"] || [string isEqualToString:@"true"] || [string isEqualToString:@"yes"];
}

static NSString *ZCDeviceID(NSDictionary *device) {
    NSString *identifier = ZCStringValue(device[@"id"]);
    if (identifier.length == 0) {
        identifier = ZCStringValue(device[@"device_id"]);
    }
    return identifier;
}

static NSString *ZCDeviceTimeString(id value) {
    NSDate *date = nil;
    if ([value isKindOfClass:[NSDate class]]) {
        date = (NSDate *)value;
    } else if ([value isKindOfClass:[NSString class]]) {
        date = ZCParseServerDate((NSString *)value);
    } else if ([value isKindOfClass:[NSNumber class]]) {
        NSTimeInterval timestamp = [(NSNumber *)value doubleValue];
        if (timestamp > 100000000000.0) timestamp /= 1000.0;
        if (timestamp > 0) date = [NSDate dateWithTimeIntervalSince1970:timestamp];
    }
    if (!date) {
        return @"未知";
    }
    return ZCRelativeTimeString(date) ?: @"未知";
}

@interface ZCDevicesViewController () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *devices;
@property (nonatomic, copy) NSString *pendingDeviceID;
@property (nonatomic, copy) NSString *pendingDeviceLabel;
@end

@implementation ZCDevicesViewController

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
    self.title = @"登录设备管理";
    self.view.backgroundColor = ZCLightBackgroundColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(refreshTapped)];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.separatorColor = ZCSeparatorColor();
    self.tableView.rowHeight = 64.0;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];

    [self loadDevices];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
}

- (void)refreshTapped {
    [self loadDevices];
}

- (void)loadDevices {
    id<ZCChatService> service = [self service];
    if (!service) {
        [ZCHUD showToastWithText:@"当前未登录"];
        return;
    }
    [ZCHUD showWithText:@"正在加载设备…"];
    [service listDevicesWithCompletion:^(NSArray *devices, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"加载失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        self.devices = devices ?: @[];
        [self.tableView reloadData];
    }];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    NSInteger count = (NSInteger)self.devices.count;
    return count > 0 ? count : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCDevicesCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCDevicesCell"];
    }
    if (self.devices.count == 0) {
        [cell configureWithTitle:@"暂无设备记录"
                        subtitle:nil
                      avatarPath:nil
                      avatarName:nil
                       rightText:nil
                      rightColor:nil
                     showChevron:NO
                      destructive:NO];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    NSDictionary *device = (NSUInteger)indexPath.row < self.devices.count ? self.devices[(NSUInteger)indexPath.row] : nil;
    NSString *label = ZCStringValue(device[@"label"]);
    if (label.length == 0) label = @"未命名设备";
    NSString *ip = ZCStringValue(device[@"ip"]);
    if (ip.length == 0) ip = @"未知 IP";
    NSString *lastSeen = ZCDeviceTimeString(device[@"last_seen_at"]);
    NSString *subtitle = [NSString stringWithFormat:@"%@ · 最近活跃 %@", ip, lastSeen];
    BOOL current = ZCDeviceIsCurrent(device);

    [cell configureWithTitle:label
                    subtitle:subtitle
                  avatarPath:nil
                  avatarName:nil
                   rightText:(current ? @"当前设备" : @"下线")
                  rightColor:(current ? ZCMutedTextColor() : ZCWarningRedColor())
                 showChevron:NO
                 destructive:NO];
    cell.selectionStyle = current ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleGray;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.devices.count) {
        return;
    }
    NSDictionary *device = self.devices[(NSUInteger)indexPath.row];
    if (ZCDeviceIsCurrent(device)) {
        return;
    }
    NSString *deviceID = ZCDeviceID(device);
    if (deviceID.length == 0) {
        ZCShowAlert(@"无法下线", @"该设备缺少有效标识");
        return;
    }
    self.pendingDeviceID = deviceID;
    self.pendingDeviceLabel = ZCStringValue(device[@"label"]);

    ZCLegacyTextInputAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"验证账号密码"
                                                    message:@"下线后，该设备需要重新登录。为保护账号，请输入当前账号密码。"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"下线", nil];
    alert.alertViewStyle = UIAlertViewStyleSecureTextInput;
    alert.tag = kZCDevicesAlertKick;
    UITextField *field = [alert textFieldAtIndex:0];
    field.placeholder = @"账号密码";
    field.secureTextEntry = YES;
    [alert show];
}

#pragma mark - Alert

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == [alertView cancelButtonIndex]) {
        return;
    }
    if (alertView.tag == kZCDevicesAlertKick) {
        NSString *password = [alertView textFieldAtIndex:0].text ?: @"";
        NSString *trimmed = [password stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length == 0) {
            ZCShowAlert(@"请输入密码", @"需要验证账号密码才能下线设备");
            return;
        }
        NSString *deviceID = self.pendingDeviceID;
        NSString *label = self.pendingDeviceLabel;
        if (deviceID.length == 0) {
            return;
        }
        id<ZCChatService> service = [self service];
        [ZCHUD showWithText:@"正在下线…"];
        [service kickDeviceWithID:deviceID password:trimmed completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"操作失败", error.localizedDescription ?: @"请稍后重试");
                return;
            }
            [ZCHUD showToastWithText:[NSString stringWithFormat:@"已下线：%@", label.length > 0 ? label : @"该设备"]];
            [self loadDevices];
        }];
    }
}

@end
