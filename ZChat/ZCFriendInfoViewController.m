#import "ZCFriendInfoViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCChatViewController.h"
#import "ZCListCell.h"
#import "ZCImageLoader.h"
#import "ZCLegacyTextInputAlertView.h"

static const NSInteger kZCUserAlertAddFriend = 1;
static const NSInteger kZCUserAlertRemark = 2;
static const NSInteger kZCUserAlertDeleteFriend = 3;
static const NSInteger kZCUserAlertRemoveMember = 4;
static const NSInteger kZCUserAlertToggleAdmin = 5;
static const NSInteger kZCUserAlertExtendCare = 6;

@interface ZCFriendInfoViewController () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate>
@property (nonatomic, copy) NSString *userID;
@property (nonatomic, copy) NSString *fallbackName;
@property (nonatomic, copy) NSString *fallbackAvatar;
@property (nonatomic, assign) BOOL fallbackIsFriend;
@property (nonatomic, strong) ZCContact *contact;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *headerCard;
@property (nonatomic, strong) UILabel *avatarLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *usernameLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, copy) NSString *currentAvatarPath;
@property (nonatomic, copy) NSString *coreAction;
@end

@implementation ZCFriendInfoViewController

- (instancetype)initWithUserID:(NSString *)userID
                          name:(NSString *)name
                        avatar:(NSString *)avatar
                      isFriend:(BOOL)isFriend {
    self = [super init];
    if (self) {
        _userID = [userID copy];
        _fallbackName = [name copy];
        _fallbackAvatar = [avatar copy];
        _fallbackIsFriend = isFriend;
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (id<ZCChatService>)service {
    return [ZCChatClient sharedClient].service;
}

- (BOOL)isOfficial {
    id<ZCChatService> service = [self service];
    return service.officialUserID.length > 0 && [service.officialUserID isEqualToString:self.userID];
}

- (void)refreshContact {
    ZCContact *found = nil;
    for (ZCContact *contact in [self service].contacts) {
        if ([contact.userID isEqualToString:self.userID]) {
            found = contact;
            break;
        }
    }
    if (found) {
        self.contact = found;
    } else if (!self.contact || ![self.contact.userID isEqualToString:self.userID]) {
        ZCContact *contact = [[ZCContact alloc] init];
        contact.userID = self.userID;
        contact.chatType = @"private";
        contact.username = self.fallbackName.length > 0 ? self.fallbackName : self.userID;
        contact.displayName = contact.username;
        contact.avatarPath = self.fallbackAvatar;
        contact.isFriend = self.fallbackIsFriend;
        self.contact = contact;
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = self.groupID.length > 0 ? @"群成员信息" : @"用户信息";
    [self refreshContact];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 48.0;
    [self.view addSubview:self.tableView];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320.0, 118.0)];
    header.backgroundColor = [UIColor clearColor];
    self.headerCard = [[UIView alloc] initWithFrame:CGRectMake(12.0, 12.0, 296.0, 94.0)];
    self.headerCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:self.headerCard];

    self.avatarLabel = [[UILabel alloc] initWithFrame:CGRectMake(14.0, 15.0, 64.0, 64.0)];
    self.avatarLabel.textColor = [UIColor whiteColor];
    self.avatarLabel.font = [UIFont boldSystemFontOfSize:24.0];
    self.avatarLabel.textAlignment = NSTextAlignmentCenter;
    self.avatarLabel.layer.cornerRadius = 32.0;
    self.avatarLabel.layer.masksToBounds = YES;
    [self.headerCard addSubview:self.avatarLabel];

    self.avatarImageView = [[UIImageView alloc] initWithFrame:self.avatarLabel.frame];
    self.avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.avatarImageView.layer.cornerRadius = 32.0;
    self.avatarImageView.layer.masksToBounds = YES;
    self.avatarImageView.hidden = YES;
    [self.headerCard addSubview:self.avatarImageView];

    self.nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(92.0, 17.0, 190.0, 26.0)];
    self.nameLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.nameLabel.backgroundColor = [UIColor clearColor];
    self.nameLabel.font = [UIFont boldSystemFontOfSize:19.0];
    [self.headerCard addSubview:self.nameLabel];

    self.usernameLabel = [[UILabel alloc] initWithFrame:CGRectMake(92.0, 44.0, 190.0, 18.0)];
    self.usernameLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.usernameLabel.backgroundColor = [UIColor clearColor];
    self.usernameLabel.font = [UIFont systemFontOfSize:13.0];
    [self.headerCard addSubview:self.usernameLabel];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(92.0, 64.0, 190.0, 16.0)];
    self.statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.statusLabel.backgroundColor = [UIColor clearColor];
    self.statusLabel.font = [UIFont systemFontOfSize:12.0];
    [self.headerCard addSubview:self.statusLabel];
    self.tableView.tableHeaderView = header;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(reloadAll)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(reloadAll)
                                                 name:ZCServiceContactsDidChangeNotification
                                               object:nil];
    [self applyTheme];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshContact];
    [self applyTheme];
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    ZCApplyCardAppearance(self.headerCard);
    self.nameLabel.textColor = ZCTextColor();
    self.usernameLabel.textColor = ZCMutedTextColor();
    self.statusLabel.textColor = ZCMutedTextColor();
    [self updateHeader];
    [self.tableView reloadData];
}

- (void)reloadAll {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refreshContact];
        [self applyTheme];
    });
}

- (void)updateHeader {
    ZCContact *contact = self.contact;
    NSString *displayName = contact.displayName.length > 0 ? contact.displayName : (contact.username.length > 0 ? contact.username : self.userID);
    self.nameLabel.text = displayName;
    self.usernameLabel.text = [NSString stringWithFormat:@"用户名：%@", contact.username.length > 0 ? contact.username : displayName];
    self.statusLabel.text = [self isOfficial] ? @"官方账号" : (contact.online ? @"在线" : @"离线");

    self.avatarLabel.text = ZCInitialForName(displayName);
    self.avatarLabel.backgroundColor = ZCAvatarColorForName(displayName);
    self.avatarLabel.hidden = NO;
    self.avatarImageView.hidden = YES;
    NSString *avatar = contact.avatarPath ?: @"";
    self.currentAvatarPath = avatar;
    self.avatarImageView.image = nil;
    if (avatar.length > 0) {
        UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:avatar maxPixelSize:128.0];
        if (cached) {
            self.avatarImageView.image = cached;
            self.avatarImageView.hidden = NO;
            self.avatarLabel.hidden = YES;
        } else {
            ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
            [[ZCImageLoader sharedLoader] loadImageForContent:avatar maxPixelSize:128.0 completion:^(UIImage *image) {
                ZCFriendInfoViewController *strongSelf = [weakSelf object];
                if (!strongSelf || ![strongSelf.currentAvatarPath isEqualToString:avatar]) {
                    return;
                }
                if (image) {
                    strongSelf.avatarImageView.image = image;
                    strongSelf.avatarImageView.hidden = NO;
                    strongSelf.avatarLabel.hidden = YES;
                }
            }];
        }
    }
}

- (NSArray *)actionRows {
    if (self.contact.isFriend) {
        if ([self isOfficial]) {
            return @[@"发送消息"];
        }
        return @[@"发送消息", @"修改备注名", @"特别关心", @"特别关心剩余次数"];
    }
    return @[@"添加好友"];
}

- (NSArray *)managementRows {
    if (self.groupID.length == 0) {
        return @[];
    }
    BOOL isOwner = [self.currentUserGroupRole isEqualToString:@"owner"];
    BOOL isAdmin = [self.currentUserGroupRole isEqualToString:@"admin"];
    BOOL targetIsOwner = [self.memberRole isEqualToString:@"owner"];
    BOOL targetIsAdmin = [self.memberRole isEqualToString:@"admin"];
    BOOL isSelf = [[self service].currentUserID isEqualToString:self.userID];
    NSMutableArray *rows = [NSMutableArray array];
    if (!isSelf && !targetIsOwner) {
        if (isOwner) {
            [rows addObject:(targetIsAdmin ? @"取消管理员" : @"设为管理员")];
        }
        if (isOwner || isAdmin) {
            [rows addObject:@"移除群成员"];
        }
    }
    return rows;
}

- (NSArray *)dangerRows {
    if (self.groupID.length > 0 || [self isOfficial]) {
        return @[];
    }
    return self.contact.isFriend ? @[@"删除好友"] : @[];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section == 0) return 0.0;
    if (section == 1) return [self managementRows].count > 0 ? 28.0 : 0.0;
    return [self dangerRows].count > 0 ? 28.0 : 0.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return 0.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    UIView *view = [[UIView alloc] initWithFrame:CGRectZero];
    view.backgroundColor = [UIColor clearColor];
    return view;
}

- (NSString *)headerTitleForSection:(NSInteger)section {
    if (section == 1) return @"群管理";
    if (section == 2) return @"";
    return nil;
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
    label.text = [self headerTitleForSection:section] ?: @"";
    [view addSubview:label];
    return view;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return [self actionRows].count;
    if (section == 1) return [self managementRows].count;
    return [self dangerRows].count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCListCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCListCell"];
    }
    if (indexPath.section == 0) {
        NSArray *rows = [self actionRows];
        NSString *title = (NSUInteger)indexPath.row < rows.count ? rows[(NSUInteger)indexPath.row] : nil;
        BOOL isCareRow = [title isEqualToString:@"特别关心"];
        BOOL isCareCountRow = [title isEqualToString:@"特别关心剩余次数"];
        NSString *rightText = nil;
        if (isCareRow) {
            rightText = ZCIsSpecialCareUserForAccount(self.userID, [self service].currentUserID) ? @"已开启" : @"未开启";
        } else if (isCareCountRow) {
            rightText = [NSString stringWithFormat:@"%ld 次", (long)[self service].carePushCount];
        }
        [cell configureWithTitle:title
                        subtitle:nil
                      avatarPath:nil
                      avatarName:nil
                       rightText:rightText
                      rightColor:nil
                     showChevron:YES
                     destructive:NO];
    } else if (indexPath.section == 1) {
        NSArray *rows = [self managementRows];
        NSString *rowTitle = (NSUInteger)indexPath.row < rows.count ? rows[(NSUInteger)indexPath.row] : nil;
        BOOL destructive = [rowTitle isEqualToString:@"移除群成员"];
        [cell configureWithTitle:rowTitle
                        subtitle:nil
                      avatarPath:nil
                      avatarName:nil
                       rightText:nil
                      rightColor:nil
                     showChevron:YES
                     destructive:destructive];
    } else {
        NSArray *rows = [self dangerRows];
        [cell configureWithTitle:((NSUInteger)indexPath.row < rows.count ? rows[(NSUInteger)indexPath.row] : nil)
                        subtitle:nil
                      avatarPath:nil
                      avatarName:nil
                       rightText:nil
                      rightColor:nil
                     showChevron:YES
                     destructive:YES];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        NSArray *rows = [self actionRows];
        if ((NSUInteger)indexPath.row >= rows.count) return;
        NSString *title = rows[(NSUInteger)indexPath.row];
        if ([title isEqualToString:@"发送消息"]) {
            [self sendMessage];
        } else if ([title isEqualToString:@"修改备注名"]) {
            [self editRemark];
        } else if ([title isEqualToString:@"添加好友"]) {
            [self addFriend];
        } else if ([title isEqualToString:@"特别关心"]) {
            [self toggleSpecialCare];
        } else if ([title isEqualToString:@"特别关心剩余次数"]) {
            [self confirmExtendCarePushes];
        }
    } else if (indexPath.section == 1) {
        NSArray *rows = [self managementRows];
        if ((NSUInteger)indexPath.row >= rows.count) return;
        NSString *title = rows[(NSUInteger)indexPath.row];
        if ([title isEqualToString:@"移除群成员"]) {
            [self confirmRemoveMember];
        } else {
            [self confirmToggleAdmin];
        }
    } else if (indexPath.section == 2 && (NSUInteger)indexPath.row < [self dangerRows].count) {
        [self confirmDeleteFriend];
    }
}

- (void)sendMessage {
    NSString *name = self.contact.displayName.length > 0 ? self.contact.displayName : self.contact.username;
    ZCChatViewController *chat = [[ZCChatViewController alloc] initWithPeerID:self.userID peerName:name];
    [self.navigationController pushViewController:chat animated:YES];
}

- (void)showInputAlertWithTitle:(NSString *)title message:(NSString *)message text:(NSString *)text tag:(NSInteger)tag {
    UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:title
                                                    message:message
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"确定", nil];
    alert.alertViewStyle = UIAlertViewStylePlainTextInput;
    alert.tag = tag;
    UITextField *field = [alert textFieldAtIndex:0];
    field.text = text ?: @"";
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    [alert show];
}

- (void)toggleSpecialCare {
    id<ZCChatService> service = [self service];
    NSString *uid = self.userID ?: @"";
    BOOL next = !ZCIsSpecialCareUserForAccount(uid, service.currentUserID);
    ZCSetSpecialCareUserForAccount(uid, service.currentUserID, next);
    [self.tableView reloadData];
    [ZCHUD showToastWithText:next ? @"已设为特别关心" : @"已取消特别关心"];
}

- (void)confirmExtendCarePushes {
    id<ZCChatService> service = [self service];
    NSInteger cost = service.careExtendCost > 0 ? service.careExtendCost : 30;
    NSString *msg = [NSString stringWithFormat:@"消耗 %ld Z积分，增加 10 次特别关心推送。\n你当前有 %ld Z积分。",
                     (long)cost, (long)service.zPointsBalance];
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"增加推送次数"
                                                    message:msg
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"确认", nil];
    alert.tag = kZCUserAlertExtendCare;
    [alert show];
}

- (void)editRemark {
    [self showInputAlertWithTitle:@"修改备注名" message:nil text:self.contact.remark tag:kZCUserAlertRemark];
}

- (void)addFriend {
    [self showInputAlertWithTitle:@"添加好友" message:@"可以填写验证消息" text:@"" tag:kZCUserAlertAddFriend];
}

- (void)confirmDeleteFriend {
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"删除好友"
                                                    message:@"确定要删除该好友吗？"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"删除", nil];
    alert.tag = kZCUserAlertDeleteFriend;
    [alert show];
}

- (void)confirmRemoveMember {
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"移除成员"
                                                    message:@"确定将该成员移出群聊吗？"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"移除", nil];
    alert.tag = kZCUserAlertRemoveMember;
    [alert show];
}

- (void)confirmToggleAdmin {
    BOOL admin = ![self.memberRole isEqualToString:@"admin"];
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:(admin ? @"设为管理员" : @"取消管理员")
                                                    message:nil
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"确定", nil];
    alert.tag = kZCUserAlertToggleAdmin;
    [alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == alertView.cancelButtonIndex) {
        return;
    }
    id<ZCChatService> service = [self service];
    if (!service) return;
    if (alertView.tag == kZCUserAlertRemark) {
        NSString *remark = [alertView textFieldAtIndex:0].text ?: @"";
        [ZCHUD showWithText:@"正在保存…"];
        [service setRemark:remark forFriendID:self.userID completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"修改失败", error.localizedDescription ?: @"无法修改备注");
                return;
            }
            [self reloadAll];
            ZCShowAlert(@"备注已修改", nil);
        }];
    } else if (alertView.tag == kZCUserAlertAddFriend) {
        NSString *message = [alertView textFieldAtIndex:0].text ?: @"";
        [ZCHUD showWithText:@"正在发送请求…"];
        [service addFriendWithID:self.userID message:message completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"添加失败", error.localizedDescription ?: @"无法添加好友");
                return;
            }
            self.fallbackIsFriend = YES;
            [self reloadAll];
            ZCShowAlert(@"已发送", @"好友请求已发送");
        }];
    } else if (alertView.tag == kZCUserAlertDeleteFriend) {
        [ZCHUD showWithText:@"正在删除…"];
        [service deleteFriendWithID:self.userID completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"删除失败", error.localizedDescription ?: @"无法删除好友");
                return;
            }
            [self.navigationController popToRootViewControllerAnimated:YES];
        }];
    } else if (alertView.tag == kZCUserAlertRemoveMember) {
        [ZCHUD showWithText:@"正在移除…"];
        [service removeGroupMember:self.userID groupID:self.groupID completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"移除失败", error.localizedDescription ?: @"无法移除成员");
                return;
            }
            [self.navigationController popViewControllerAnimated:YES];
        }];
    } else if (alertView.tag == kZCUserAlertExtendCare) {
        [ZCHUD showWithText:@"正在续费…"];
        [service extendCarePushesWithCompletion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"续费失败", error.localizedDescription ?: @"Z积分不足或网络异常");
                return;
            }
            [self.tableView reloadData];
            [ZCHUD showToastWithText:[NSString stringWithFormat:@"已增加 10 次，剩余 %ld 次", (long)service.carePushCount]];
        }];
    } else if (alertView.tag == kZCUserAlertToggleAdmin) {
        BOOL admin = ![self.memberRole isEqualToString:@"admin"];
        [ZCHUD showWithText:@"正在处理…"];
        [service setGroupAdmin:admin forUserID:self.userID groupID:self.groupID completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"操作失败", error.localizedDescription ?: @"无法设置管理员");
                return;
            }
            [self.navigationController popViewControllerAnimated:YES];
        }];
    }
}

@end
