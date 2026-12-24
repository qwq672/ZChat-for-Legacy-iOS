#import "ZCGroupInfoViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCContact.h"
#import "ZCChatClient.h"
#import "ZCChatViewController.h"
#import "ZCFriendInfoViewController.h"
#import "ZCListCell.h"
#import "ZCImageLoader.h"
#import "ZCLegacyTextInputAlertView.h"
#import "ZCJuboShareViewController.h"

static const NSInteger kZCGroupAlertRename = 301;
static const NSInteger kZCGroupAlertAnnouncement = 302;
static const NSInteger kZCGroupAlertLeave = 303;
static const NSInteger kZCGroupAlertDisband = 304;
static const NSInteger kZCGroupAlertJoin = 305;
static const NSInteger kZCGroupActionSheetAvatar = 310;
static const NSInteger kZCGroupActionSheetRecommend = 311;
static const NSInteger kZCGroupMemberCollapseLimit = 8;

@interface ZCGroupInfoViewController () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate, UIActionSheetDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, copy) NSString *groupKey;
@property (nonatomic, copy) NSString *groupID;
@property (nonatomic, copy) NSString *fallbackName;
@property (nonatomic, strong) ZCContact *fallbackGroup;
@property (nonatomic, strong) ZCContact *group;
@property (nonatomic, strong) NSArray *members;
@property (nonatomic, assign) BOOL membersExpanded;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *headerCard;
@property (nonatomic, strong) UILabel *avatarLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, copy) NSString *currentAvatarPath;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) UILabel *announcementLabel;
@end

@implementation ZCGroupInfoViewController

- (instancetype)initWithGroupKey:(NSString *)groupKey groupName:(NSString *)groupName {
    self = [super init];
    if (self) {
        _groupKey = [groupKey copy];
        _groupID = [ZCChatIDFromKey(groupKey) copy];
        _fallbackName = [groupName copy];
        _members = @[];
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (instancetype)initWithGroup:(ZCContact *)group {
    self = [self initWithGroupKey:group.userID groupName:group.username];
    if (self) {
        _fallbackGroup = group;
    }
    return self;
}

- (id<ZCChatService>)service {
    return [ZCChatClient sharedClient].service;
}

- (void)refreshGroup {
    ZCContact *found = nil;
    for (ZCContact *contact in [self service].contacts) {
        if ([contact.userID isEqualToString:self.groupKey]) {
            found = contact;
            break;
        }
    }
    if (found) {
        self.group = found;
    } else if (!self.group) {
        if (self.fallbackGroup) {
            self.group = self.fallbackGroup;
        } else {
            ZCContact *group = [[ZCContact alloc] init];
            group.userID = self.groupKey;
            group.chatType = @"group";
            group.username = self.fallbackName.length > 0 ? self.fallbackName : @"群聊";
            group.displayName = group.username;
            group.isMember = YES;
            group.role = @"member";
            self.group = group;
        }
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"群聊信息";
    [self refreshGroup];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 48.0;
    [self.view addSubview:self.tableView];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320.0, 156.0)];
    header.backgroundColor = [UIColor clearColor];
    self.headerCard = [[UIView alloc] initWithFrame:CGRectMake(12.0, 12.0, 296.0, 132.0)];
    self.headerCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:self.headerCard];

    self.avatarLabel = [[UILabel alloc] initWithFrame:CGRectMake(14.0, 14.0, 64.0, 64.0)];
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

    self.countLabel = [[UILabel alloc] initWithFrame:CGRectMake(92.0, 45.0, 190.0, 18.0)];
    self.countLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.countLabel.backgroundColor = [UIColor clearColor];
    self.countLabel.font = [UIFont systemFontOfSize:13.0];
    [self.headerCard addSubview:self.countLabel];

    self.announcementLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 82.0, 264.0, 40.0)];
    self.announcementLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.announcementLabel.backgroundColor = [UIColor clearColor];
    self.announcementLabel.font = [UIFont systemFontOfSize:12.0];
    self.announcementLabel.numberOfLines = 2;
    [self.headerCard addSubview:self.announcementLabel];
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
    if ([self isMember]) {
        [self fetchMembers];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshGroup];
    [self applyTheme];
    if ([self isMember]) {
        [self fetchMembers];
    }
}

- (void)fetchMembers {
    id<ZCChatService> service = [self service];
    if (!service) return;
    [service fetchGroupMembersWithGroupID:self.groupID completion:^(NSArray *members, NSError *error) {
        if (!error && members) {
            self.members = members;
            if (self.group && self.members.count > self.group.memberCount) {
                self.group.memberCount = self.members.count;
            }
            [self updateHeader];
            [self.tableView reloadData];
        }
    }];
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    ZCApplyCardAppearance(self.headerCard);
    self.nameLabel.textColor = ZCTextColor();
    self.countLabel.textColor = ZCMutedTextColor();
    self.announcementLabel.textColor = ZCMutedTextColor();
    [self updateHeader];
    [self.tableView reloadData];
}

- (void)reloadAll {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refreshGroup];
        [self applyTheme];
    });
}

- (void)updateHeader {
    ZCContact *group = self.group;
    NSString *name = group.displayName.length > 0 ? group.displayName : (group.username.length > 0 ? group.username : self.fallbackName);
    self.nameLabel.text = name.length > 0 ? name : @"群聊";
    NSInteger count = self.members.count > 0 ? self.members.count : group.memberCount;
    self.countLabel.text = [NSString stringWithFormat:@"%ld 名成员", (long)count];
    NSString *announcement = group.announcement.length > 0 ? group.announcement : @"暂无群公告";
    self.announcementLabel.text = [NSString stringWithFormat:@"群公告：%@", announcement];

    self.avatarLabel.text = @"群";
    self.avatarLabel.backgroundColor = ZCAvatarColorForName(name);
    self.avatarLabel.hidden = NO;
    self.avatarImageView.hidden = YES;
    NSString *avatar = group.avatarPath ?: @"";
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
                ZCGroupInfoViewController *strongSelf = [weakSelf object];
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

- (BOOL)isOwner {
    return [self.group.role isEqualToString:@"owner"];
}

- (BOOL)isAdmin {
    return [self.group.role isEqualToString:@"admin"] || [self isOwner];
}

- (BOOL)isMember {
    return self.group.isMember;
}

- (NSArray *)groupRows {
    if (![self isMember]) {
        return @[@"加入群聊"];
    }
    return @[@"进入群聊", @"邀请好友加入群聊"];
}

- (NSArray *)managementRows {
    if (![self isMember]) return @[];
    NSMutableArray *rows = [NSMutableArray array];
    if ([self isOwner]) {
        [rows addObject:@"更换群头像"];
        [rows addObject:@"修改群名称"];
    }
    if ([self isAdmin]) {
        [rows addObject:@"修改群公告"];
        [rows addObject:@"允许所有人直接入群"];
        [rows addObject:@"可被搜索"];
        [rows addObject:@"推荐群聊"];
    }
    return rows;
}

- (NSArray *)operationRows {
    if (![self isMember]) return @[];
    if ([self isOwner]) {
        return @[@"退出群聊", @"解散群聊"];
    }
    return @[@"退出群聊"];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section == 0) return 0.0;
    if (section == 1) return [self managementRows].count > 0 ? 28.0 : 0.0;
    if (section == 2) return [self isMember] ? 28.0 : 0.0;
    return [self operationRows].count > 0 ? 28.0 : 0.0;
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
    if (section == 2) return @"群成员";
    if (section == 3) return @"";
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
    return 4;
}

- (NSInteger)displayedMemberCount {
    if (self.membersExpanded || self.members.count <= kZCGroupMemberCollapseLimit) {
        return (NSInteger)self.members.count;
    }
    return kZCGroupMemberCollapseLimit;
}

- (BOOL)hasMemberToggleRow {
    return self.isMember && self.members.count > kZCGroupMemberCollapseLimit;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return [self groupRows].count;
    if (section == 1) return [self managementRows].count;
    if (section == 2) {
        if (![self isMember]) return 0;
        return [self displayedMemberCount] + ([self hasMemberToggleRow] ? 1 : 0);
    }
    return [self operationRows].count;
}

- (NSString *)roleTitleForMember:(ZCContact *)member {
    if ([member.role isEqualToString:@"owner"]) return @"群主";
    if ([member.role isEqualToString:@"admin"]) return @"管理员";
    return @"";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ZCListCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCListCell"];
    if (!cell) {
        cell = [[ZCListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCListCell"];
    }
    if (indexPath.section == 0) {
        NSArray *groupRows = [self groupRows];
        [cell configureWithTitle:((NSUInteger)indexPath.row < groupRows.count ? groupRows[(NSUInteger)indexPath.row] : nil)
                        subtitle:nil
                      avatarPath:nil
                      avatarName:nil
                       rightText:nil
                      rightColor:nil
                     showChevron:YES
                     destructive:NO];
    } else if (indexPath.section == 1) {
        NSArray *managementRows = [self managementRows];
        NSString *title = (NSUInteger)indexPath.row < managementRows.count ? managementRows[(NSUInteger)indexPath.row] : nil;
        BOOL isJoinRow = [title isEqualToString:@"允许所有人直接入群"];
        NSString *rightText = isJoinRow ? (self.group.allowAllJoin ? @"已开启" : @"已关闭") : nil;
        id<ZCChatService> service = [self service];
        if ([title isEqualToString:@"可被搜索"]) {
            rightText = [service groupSearchableForGroupID:self.groupID] ? @"已开启" : @"已关闭";
        } else if ([title isEqualToString:@"推荐群聊"]) {
            rightText = [service groupRecommendedForGroupID:self.groupID] ? @"已推荐" : @"未推荐";
        }
        [cell configureWithTitle:title
                        subtitle:nil
                      avatarPath:nil
                      avatarName:nil
                       rightText:rightText
                      rightColor:nil
                     showChevron:YES
                     destructive:NO];
    } else if (indexPath.section == 2) {
        NSInteger displayed = [self displayedMemberCount];
        if (indexPath.row >= displayed) {
            NSString *title = self.membersExpanded ? @"收起成员列表" : [NSString stringWithFormat:@"展开全部成员（共 %ld 人）", (long)self.members.count];
            [cell configureWithTitle:title
                            subtitle:nil
                          avatarPath:nil
                          avatarName:nil
                           rightText:nil
                          rightColor:nil
                         showChevron:NO
                         destructive:NO];
        } else {
            ZCContact *member = (NSUInteger)indexPath.row < self.members.count ? self.members[(NSUInteger)indexPath.row] : nil;
            NSString *name = member.displayName.length > 0 ? member.displayName : member.username;
            [cell configureWithTitle:name
                            subtitle:nil
                          avatarPath:member.avatarPath
                          avatarName:name
                           rightText:[self roleTitleForMember:member]
                          rightColor:nil
                         showChevron:YES
                         destructive:NO];
        }
    } else {
        NSArray *rows = [self operationRows];
        NSString *title = (NSUInteger)indexPath.row < rows.count ? rows[(NSUInteger)indexPath.row] : nil;
        [cell configureWithTitle:title
                        subtitle:nil
                      avatarPath:nil
                      avatarName:nil
                       rightText:nil
                      rightColor:nil
                     showChevron:NO
                     destructive:YES];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        NSArray *rows = [self groupRows];
        if ((NSUInteger)indexPath.row >= rows.count) return;
        NSString *title = rows[(NSUInteger)indexPath.row];
        if ([title isEqualToString:@"进入群聊"]) {
            ZCChatViewController *chat = [[ZCChatViewController alloc] initWithPeerID:self.groupKey peerName:self.group.displayName];
            [self.navigationController pushViewController:chat animated:YES];
        } else if ([title isEqualToString:@"邀请好友加入群聊"]) {
            [self inviteFriendsTapped];
        } else {
            [self joinGroupTapped];
        }
    } else if (indexPath.section == 1) {
        NSArray *rows = [self managementRows];
        if ((NSUInteger)indexPath.row >= rows.count) return;
        NSString *title = rows[(NSUInteger)indexPath.row];
        if ([title isEqualToString:@"更换群头像"]) {
            [self changeGroupAvatarTapped];
        } else if ([title isEqualToString:@"修改群名称"]) {
            [self renameGroupTapped];
        } else if ([title isEqualToString:@"修改群公告"]) {
            [self announcementTapped];
        } else if ([title isEqualToString:@"允许所有人直接入群"]) {
            [self toggleAllowAllJoinTapped];
        } else if ([title isEqualToString:@"可被搜索"]) {
            [self toggleGroupSearchableTapped];
        } else if ([title isEqualToString:@"推荐群聊"]) {
            [self recommendGroupTapped];
        }
    } else if (indexPath.section == 2) {
        NSInteger displayed = [self displayedMemberCount];
        if (indexPath.row >= displayed) {
            self.membersExpanded = !self.membersExpanded;
            [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:2] withRowAnimation:UITableViewRowAnimationFade];
        } else {
            if ((NSUInteger)indexPath.row >= self.members.count) return;
            ZCContact *member = self.members[(NSUInteger)indexPath.row];
            ZCFriendInfoViewController *info = [[ZCFriendInfoViewController alloc] initWithUserID:member.userID
                                                                                            name:member.username
                                                                                          avatar:member.avatarPath
                                                                                        isFriend:member.isFriend];
            info.groupID = self.groupID;
            info.memberRole = member.role;
            info.currentUserGroupRole = self.group.role;
            [self.navigationController pushViewController:info animated:YES];
        }
    } else {
        NSArray *rows = [self operationRows];
        if ((NSUInteger)indexPath.row >= rows.count) return;
        NSString *title = rows[(NSUInteger)indexPath.row];
        if ([title isEqualToString:@"解散群聊"]) {
            [self confirmDisband];
        } else {
            [self confirmLeave];
        }
    }
}

- (void)inviteFriendsTapped {
    id<ZCChatService> service = [self service];
    if (!service) return;
    NSInteger gid = [self.groupID longLongValue];
    if (gid <= 0) {
        ZCShowAlert(@"无法邀请", @"群信息无效，请稍后重试");
        return;
    }
    NSString *name = self.group.username ?: self.fallbackName ?: @"群聊";
    if (name.length > 30) name = [name substringToIndex:30];
    NSString *avatar = self.group.avatarPath ?: @"";
    if (avatar.length > 200) avatar = [avatar substringToIndex:200];
    NSString *fromName = service.currentUsername ?: @"";
    if (fromName.length > 20) fromName = [fromName substringToIndex:20];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    [fmt setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    NSString *nowStr = [fmt stringFromDate:[NSDate date]];
    NSDictionary *card = @{
        @"__zchat_group_invite": @1,
        @"gid": @(gid),
        @"name": name,
        @"avatar": avatar,
        @"members": @((NSInteger)MAX((NSInteger)self.group.memberCount, (NSInteger)self.members.count)),
        @"from": @([service.currentUserID integerValue]),
        @"from_name": fromName,
        @"at": nowStr ?: @""
    };
    NSData *data = ZCJSONSerializeObject(card);
    NSString *json = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    if (!json) {
        ZCShowAlert(@"无法邀请", @"群邀请卡片生成失败");
        return;
    }
    ZCJuboShareViewController *picker = [[ZCJuboShareViewController alloc] initWithCardJSON:json title:@"发送群邀请"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    ZCApplyNavigationBarAppearance(nav.navigationBar);
    ZCPresentModalController(self, nav, YES);
}

- (void)toggleAllowAllJoinTapped {
    id<ZCChatService> service = [self service];
    if (!service || self.groupID.length == 0) return;
    [ZCHUD showWithText:@"正在设置…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service toggleGroupAllowAllJoinWithID:self.groupID completion:^(NSError *error) {
        [ZCHUD hide];
        ZCGroupInfoViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        if (error) {
            ZCShowAlert(@"设置失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        [strongSelf refreshGroup];
        [strongSelf.tableView reloadData];
    }];
}

- (void)toggleGroupSearchableTapped {
    id<ZCChatService> service = [self service];
    if (!service || self.groupID.length == 0) return;
    BOOL next = ![service groupSearchableForGroupID:self.groupID];
    [ZCHUD showWithText:@"正在设置…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service setGroupSearchable:next groupID:self.groupID completion:^(NSError *error) {
        [ZCHUD hide];
        ZCGroupInfoViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        if (error) {
            ZCShowAlert(@"设置失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        [ZCHUD showToastWithText:next ? @"已开启群聊「可被搜索」" : @"已关闭群聊「可被搜索」"];
        [strongSelf.tableView reloadData];
    }];
}

- (void)recommendGroupTapped {
    id<ZCChatService> service = [self service];
    BOOL rec = [service groupRecommendedForGroupID:self.groupID];
    NSMutableArray *titles = [NSMutableArray array];
    if (rec) {
        [titles addObject:@"延长推荐"];
        [titles addObject:@"关闭推荐"];
    } else {
        [titles addObject:@"推荐群聊"];
    }
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"群推荐有效期 24 小时，推荐与延长将消耗 Z 积分"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                         destructiveButtonTitle:(rec ? @"关闭推荐" : nil)
                                              otherButtonTitles:nil];
    for (NSString *t in titles) {
        if ([t isEqualToString:@"关闭推荐"]) continue;
        [sheet addButtonWithTitle:t];
    }
    sheet.tag = kZCGroupActionSheetRecommend;
    ZCShowActionSheet(sheet, self.view);
}

- (void)runGroupRecommendAction:(NSString *)op {
    id<ZCChatService> service = [self service];
    if (!service || self.groupID.length == 0) return;
    [ZCHUD showWithText:@"正在提交…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service setGroupRecommendAction:op groupID:self.groupID completion:^(NSError *error) {
        [ZCHUD hide];
        ZCGroupInfoViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        if (error) {
            ZCShowAlert(@"操作失败", error.localizedDescription ?: @"请检查 Z 积分余额后重试");
            return;
        }
        [strongSelf.tableView reloadData];
        [ZCHUD showToastWithText:[op isEqualToString:@"cancel"] ? @"已关闭推荐" : @"推荐设置已更新"];
    }];
}

- (void)joinGroupTapped {
    UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"加入群聊"
                                                    message:@"可选：填写入群理由"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"申请加入", nil];
    alert.alertViewStyle = UIAlertViewStylePlainTextInput;
    alert.tag = kZCGroupAlertJoin;
    [alert show];
}

- (void)renameGroupTapped {
    UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"修改群名称"
                                                    message:nil
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"确定", nil];
    alert.alertViewStyle = UIAlertViewStylePlainTextInput;
    alert.tag = kZCGroupAlertRename;
    [alert textFieldAtIndex:0].text = self.group.username ?: @"";
    [alert show];
}

- (void)announcementTapped {
    UIAlertView *alert = [[ZCLegacyTextInputAlertView alloc] initWithTitle:@"修改群公告"
                                                    message:nil
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"确定", nil];
    alert.alertViewStyle = UIAlertViewStylePlainTextInput;
    alert.tag = kZCGroupAlertAnnouncement;
    [alert textFieldAtIndex:0].text = self.group.announcement ?: @"";
    [alert show];
}

- (void)confirmLeave {
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"退出群聊"
                                                    message:@"确定要退出该群聊吗？"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"退出", nil];
    alert.tag = kZCGroupAlertLeave;
    [alert show];
}

- (void)confirmDisband {
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"解散群聊"
                                                    message:@"确定要解散该群聊吗？此操作不可恢复。"
                                                   delegate:self
                                          cancelButtonTitle:@"取消"
                                          otherButtonTitles:@"解散", nil];
    alert.tag = kZCGroupAlertDisband;
    [alert show];
}

- (void)changeGroupAvatarTapped {
    UIActionSheet *sheet = nil;
    if ([UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
        sheet = [[UIActionSheet alloc] initWithTitle:@"更换群头像"
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"拍照", @"从相册选择", nil];
    } else {
        sheet = [[UIActionSheet alloc] initWithTitle:@"更换群头像"
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"从相册选择", nil];
    }
    sheet.tag = kZCGroupActionSheetAvatar;
    ZCShowActionSheet(sheet, self.view);
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex < 0 || buttonIndex >= actionSheet.numberOfButtons) return;
    NSString *title = [actionSheet buttonTitleAtIndex:buttonIndex];
    if (actionSheet.tag == kZCGroupActionSheetRecommend) {
        if ([title isEqualToString:@"推荐群聊"] || [title isEqualToString:@"延长推荐"]) {
            [self runGroupRecommendAction:@"recommend"];
        } else if ([title isEqualToString:@"关闭推荐"]) {
            [self runGroupRecommendAction:@"cancel"];
        }
        return;
    }
    if ([title isEqualToString:@"拍照"]) {
        [self presentImagePickerWithSourceType:UIImagePickerControllerSourceTypeCamera];
    } else if ([title isEqualToString:@"从相册选择"]) {
        [self presentImagePickerWithSourceType:UIImagePickerControllerSourceTypePhotoLibrary];
    }
}

- (void)presentImagePickerWithSourceType:(UIImagePickerControllerSourceType)sourceType {
    if (![UIImagePickerController isSourceTypeAvailable:sourceType]) {
        ZCShowAlert(@"无法打开", @"当前设备不支持此图片来源");
        return;
    }
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = sourceType;
    picker.delegate = self;
    picker.allowsEditing = YES;
    ZCPresentModalController(self, picker, YES);
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *image = [info objectForKey:UIImagePickerControllerEditedImage];
    if (!image) {
        image = [info objectForKey:UIImagePickerControllerOriginalImage];
    }
    ZCDismissModalController(picker, YES, ^{
        if (image) {
            [self uploadGroupAvatarImage:image];
        }
    });
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    ZCDismissModalController(picker, YES, nil);
}

- (void)uploadGroupAvatarImage:(UIImage *)image {
    id<ZCChatService> service = [self service];
    if (!service) return;
    NSData *data = [ZCImageLoader jpegDataForImage:image maxPixelSize:512.0 quality:0.82];
    if (data.length == 0) {
        ZCShowAlert(@"上传失败", @"无法读取所选图片");
        return;
    }
    NSString *localPath = [ZCImageLoader saveUploadImageData:data];
    if (localPath.length == 0) {
        ZCShowAlert(@"上传失败", @"无法保存图片");
        return;
    }
    [ZCHUD showWithText:@"正在上传群头像…"];
    [service uploadGroupAvatarData:data groupID:self.groupID localPath:localPath completion:^(NSString *avatarURL, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"上传失败", error.localizedDescription ?: @"群头像未能上传");
            return;
        }
        [self refreshGroup];
        [self updateHeader];
        ZCShowAlert(@"群头像已更新", nil);
    }];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == alertView.cancelButtonIndex) {
        return;
    }
    id<ZCChatService> service = [self service];
    if (!service) return;
    if (alertView.tag == kZCGroupAlertRename) {
        NSString *name = [alertView textFieldAtIndex:0].text ?: @"";
        [ZCHUD showWithText:@"正在保存…"];
        [service renameGroupWithID:self.groupID name:name completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"修改失败", error.localizedDescription ?: @"无法修改群名称");
                return;
            }
            [self refreshGroup];
            [self applyTheme];
        }];
    } else if (alertView.tag == kZCGroupAlertAnnouncement) {
        NSString *announcement = [alertView textFieldAtIndex:0].text ?: @"";
        [ZCHUD showWithText:@"正在保存…"];
        [service setGroupAnnouncement:announcement groupID:self.groupID completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"修改失败", error.localizedDescription ?: @"无法修改群公告");
                return;
            }
            [self refreshGroup];
            [self applyTheme];
        }];
    } else if (alertView.tag == kZCGroupAlertLeave) {
        [ZCHUD showWithText:@"正在退出…"];
        [service leaveGroupWithID:self.groupID completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"退出失败", error.localizedDescription ?: @"无法退出群聊");
                return;
            }
            [self.navigationController popToRootViewControllerAnimated:YES];
        }];
    } else if (alertView.tag == kZCGroupAlertDisband) {
        [ZCHUD showWithText:@"正在解散…"];
        [service disbandGroupWithID:self.groupID completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"解散失败", error.localizedDescription ?: @"无法解散群聊");
                return;
            }
            [self.navigationController popToRootViewControllerAnimated:YES];
        }];
    } else if (alertView.tag == kZCGroupAlertJoin) {
        NSString *message = [alertView textFieldAtIndex:0].text ?: @"";
        [ZCHUD showWithText:@"正在申请…"];
        [service joinGroupWithID:self.groupID message:message completion:^(ZCContact *group, NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"申请失败", error.localizedDescription ?: @"无法加入群聊");
                return;
            }
            [self refreshGroup];
            [self applyTheme];
            if (group) {
                ZCShowAlert(@"已加入群聊", nil);
            } else {
                ZCShowAlert(@"申请已发送", @"请等待群主或管理员同意");
            }
        }];
    }
}

@end
