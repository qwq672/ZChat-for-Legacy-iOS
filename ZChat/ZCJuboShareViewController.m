#import "ZCJuboShareViewController.h"
#import "ZCJuboPost.h"
#import "ZCChatClient.h"
#import "ZCContact.h"
#import "ZCUI.h"
#import "ZCUtil.h"

@interface ZCJuboShareViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) ZCJuboPost *post;
@property (nonatomic, copy) NSString *cardJSON;
@property (nonatomic, copy) NSString *customTitle;
@property (nonatomic, strong) NSArray *contacts;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, assign) BOOL sending;
@end

@implementation ZCJuboShareViewController

- (instancetype)initWithCardJSON:(NSString *)cardJSON title:(NSString *)title {
    self = [super init];
    if (self) {
        _cardJSON = [cardJSON copy];
        _customTitle = [title copy];
    }
    return self;
}

- (instancetype)initWithPost:(ZCJuboPost *)post {
    self = [self initWithCardJSON:nil title:nil];
    if (self) {
        _post = post;
        NSString *name = post.name ?: @"";
        NSString *avatar = post.avatar ?: @"";
        NSDictionary *card = @{
            @"__zchat_jubo_card": @1,
            @"id": @([post.postID integerValue]),
            @"name": [name substringToIndex:MIN((NSUInteger)40, name.length)],
            @"avatar": [avatar substringToIndex:MIN((NSUInteger)200, avatar.length)],
            @"preview": ZCJuboExcerpt(post.content, 80),
            @"created_at": @((long long)(post.createdAt ? [post.createdAt timeIntervalSince1970] : 0))
        };
        NSData *data = ZCJSONSerializeObject(card);
        _cardJSON = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = self.customTitle.length > 0 ? self.customTitle : @"转发巨博";
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                                             style:UIBarButtonItemStyleBordered
                                                                            target:self
                                                                            action:@selector(closeTapped)];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = ZCLightBackgroundColor();
    self.tableView.separatorColor = ZCSeparatorColor();
    [self.view addSubview:self.tableView];

    self.emptyLabel = [[UILabel alloc] initWithFrame:self.view.bounds];
    self.emptyLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.emptyLabel.backgroundColor = [UIColor clearColor];
    self.emptyLabel.textColor = ZCMutedTextColor();
    self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.text = @"还没有可以转发的会话";
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    NSArray *all = service ? [service contacts] : @[];
    NSMutableArray *list = [NSMutableArray array];
    for (id obj in all) {
        if ([obj isKindOfClass:[ZCContact class]]) {
            ZCContact *c = (ZCContact *)obj;
            if (c.userID.length > 0) [list addObject:c];
        }
    }
    self.contacts = [list copy];
    self.emptyLabel.hidden = self.contacts.count > 0;

    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.tableView.backgroundColor = ZCLightBackgroundColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self.tableView reloadData];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.customTitle.length > 0 ? self.customTitle : @"选择要发送到的会话";
}

- (void)closeTapped {
    if ([self respondsToSelector:@selector(dismissViewControllerAnimated:completion:)]) {
        [self dismissViewControllerAnimated:YES completion:nil];
    } else {
        [self dismissModalViewControllerAnimated:YES];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.contacts.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *key = @"ZCJuboShareCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:key];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:key];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    if ((NSUInteger)indexPath.row < self.contacts.count) {
        ZCContact *c = [self.contacts objectAtIndex:(NSUInteger)indexPath.row];
        cell.textLabel.text = c.displayName.length > 0 ? c.displayName : (c.username.length > 0 ? c.username : c.userID);
        cell.textLabel.textColor = ZCTextColor();
        cell.detailTextLabel.text = [c.chatType isEqualToString:@"group"] ? @"群聊" : @"私聊";
        cell.detailTextLabel.textColor = ZCMutedTextColor();
        cell.backgroundColor = ZCSurfaceColor();
    }
    if (!ZCIsFlatStyle()) ZCApplySkeuoCellAppearance(cell);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.sending || (NSUInteger)indexPath.row >= self.contacts.count) return;
    if (self.cardJSON.length == 0) return;
    ZCContact *c = [self.contacts objectAtIndex:(NSUInteger)indexPath.row];
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) {
        ZCShowAlert(@"无法转发", @"当前未连接，请稍后重试");
        return;
    }
    self.sending = YES;
    [ZCHUD showWithText:@"转发中…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service sendText:self.cardJSON toPeer:c.userID completion:^(ZCMessage *message, NSError *error) {
        ZCJuboShareViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        strongSelf.sending = NO;
        if (error) {
            [ZCHUD hide];
            ZCShowAlert(@"转发失败", error.localizedDescription ?: @"消息未能发出");
            return;
        }
        [ZCHUD showToastWithText:@"已转发"];
        [strongSelf closeTapped];
    }];
}

@end
