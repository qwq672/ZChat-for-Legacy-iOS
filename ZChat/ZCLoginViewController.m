#import "ZCLoginViewController.h"
#import "ZCUI.h"
#import "ZCQQTheme.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCSession.h"
#import "ZCBootTrace.h"

static NSString * const kZCLoginRegisterURLString = @"https://zeroid.appdoge.cn/?app=zchat&view=register";
static NSString * const kZCLoginForgotURLString = @"https://zeroid.appdoge.cn/?app=zchat&view=forgot";
static const CGFloat kZCLoginTopBarHeight = 44.0;
static const CGFloat kZCLoginRowHeight = 46.0;

@interface ZCLoginViewController () <UITextFieldDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) UINavigationBar *topBar;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIBarButtonItem *loginButton;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIImageView *qqBgView;
@property (nonatomic, strong) UIImageView *penguinImageView;
@property (nonatomic, strong) UIImageView *wordmarkImageView;
@property (nonatomic, strong) UIView *formCard;
@property (nonatomic, strong) UIView *accountRow;
@property (nonatomic, strong) UIView *passwordRow;
@property (nonatomic, strong) UIView *passwordDivider;
@property (nonatomic, strong) UILabel *accountLabel;
@property (nonatomic, strong) UILabel *passwordLabel;
@property (nonatomic, strong) UITextField *usernameField;
@property (nonatomic, strong) UITextField *passwordField;
@property (nonatomic, strong) UIView *rememberCard;
@property (nonatomic, strong) UILabel *rememberLabel;
@property (nonatomic, strong) UISwitch *rememberSwitch;
@property (nonatomic, strong) UIButton *registerButton;
@property (nonatomic, strong) UIButton *forgotButton;
@property (nonatomic, strong) UIButton *offlineButton;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, assign) BOOL onlineMode;
@property (nonatomic, assign) NSInteger keyboardHeight;
@property (nonatomic, assign) UITextField *activeField;
@property (nonatomic, assign) BOOL loggingIn;
@end

@implementation ZCLoginViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        _onlineMode = YES;
    }
    return self;
}

- (UILabel *)makeRowLabelWithText:(NSString *)text {
    UILabel *label = [[UILabel alloc] init];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = ZCTextColor();
    label.font = [UIFont systemFontOfSize:16.0];
    label.text = text;
    return label;
}

- (void)viewDidLoad {
    ZCBootTrace(@"login_viewDidLoad_begin");
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.topBar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, kZCLoginTopBarHeight)];
    self.topBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    UINavigationItem *item = [[UINavigationItem alloc] initWithTitle:@"ZChat"];
    UIView *titleView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 92.0, 32.0)];
    UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"zchat_logo.png"]];
    iconView.frame = CGRectMake(0, 2.0, 28.0, 28.0);
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    [titleView addSubview:iconView];

    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(32.0, 0, 60.0, 32.0)];
    self.titleLabel.backgroundColor = [UIColor clearColor];
    self.titleLabel.textColor = ZCNavigationBarTitleColor();
    self.titleLabel.font = [UIFont boldSystemFontOfSize:17.0];
    self.titleLabel.text = @"ZChat";
    [titleView addSubview:self.titleLabel];
    item.titleView = titleView;

    self.loginButton = [[UIBarButtonItem alloc] initWithTitle:@"登录"
                                                       style:UIBarButtonItemStyleBordered
                                                      target:self
                                                      action:@selector(loginTapped)];
    item.rightBarButtonItem = self.loginButton;
    self.topBar.items = @[item];
    [self.view addSubview:self.topBar];

    self.scrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0, kZCLoginTopBarHeight, self.view.bounds.size.width,
                                                                     MAX(0.0, self.view.bounds.size.height - kZCLoginTopBarHeight))];
    self.scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.scrollView.backgroundColor = [UIColor clearColor];
    self.scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:self.scrollView];

    self.penguinImageView = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"qq_penguin"]];
    self.penguinImageView.contentMode = UIViewContentModeScaleAspectFit;
    self.penguinImageView.backgroundColor = [UIColor clearColor];
    [self.scrollView addSubview:self.penguinImageView];
    self.wordmarkImageView = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"qq_wordmark"]];
    self.wordmarkImageView.contentMode = UIViewContentModeScaleAspectFit;
    self.wordmarkImageView.backgroundColor = [UIColor clearColor];
    [self.scrollView addSubview:self.wordmarkImageView];

    self.formCard = [[UIView alloc] init];
    [self.scrollView addSubview:self.formCard];

    self.accountRow = [[UIView alloc] init];
    self.accountRow.backgroundColor = [UIColor clearColor];
    [self.formCard addSubview:self.accountRow];

    self.accountLabel = [self makeRowLabelWithText:@"帐号"];
    [self.accountRow addSubview:self.accountLabel];

    self.usernameField = [[UITextField alloc] init];
    self.usernameField.borderStyle = UITextBorderStyleNone;
    self.usernameField.backgroundColor = [UIColor clearColor];
    self.usernameField.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    self.usernameField.font = [UIFont systemFontOfSize:16.0];
    self.usernameField.textColor = ZCTextColor();
    self.usernameField.placeholder = @"ZeroID 用户名或邮箱";
    self.usernameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.usernameField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.usernameField.returnKeyType = UIReturnKeyNext;
    self.usernameField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.usernameField.delegate = self;
    [self.accountRow addSubview:self.usernameField];

    self.passwordRow = [[UIView alloc] init];
    self.passwordRow.backgroundColor = [UIColor clearColor];
    [self.formCard addSubview:self.passwordRow];

    self.passwordLabel = [self makeRowLabelWithText:@"密码"];
    [self.passwordRow addSubview:self.passwordLabel];

    self.passwordField = [[UITextField alloc] init];
    self.passwordField.borderStyle = UITextBorderStyleNone;
    self.passwordField.backgroundColor = [UIColor clearColor];
    self.passwordField.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    self.passwordField.font = [UIFont systemFontOfSize:16.0];
    self.passwordField.textColor = ZCTextColor();
    self.passwordField.placeholder = @"密码";
    self.passwordField.secureTextEntry = YES;
    self.passwordField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.passwordField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.passwordField.returnKeyType = UIReturnKeyGo;
    self.passwordField.delegate = self;
    [self.passwordRow addSubview:self.passwordField];

    self.passwordDivider = [[UIView alloc] init];
    self.passwordDivider.backgroundColor = ZCColorFromHex(0xD7D9DD);
    [self.formCard addSubview:self.passwordDivider];

    self.rememberCard = [[UIView alloc] init];
    [self.scrollView addSubview:self.rememberCard];

    self.rememberLabel = [[UILabel alloc] init];
    self.rememberLabel.backgroundColor = [UIColor clearColor];
    self.rememberLabel.textColor = ZCTextColor();
    self.rememberLabel.font = [UIFont systemFontOfSize:15.0];
    self.rememberLabel.text = @"记住登录状态（21 天）";
    [self.rememberCard addSubview:self.rememberLabel];

    self.rememberSwitch = [[UISwitch alloc] init];
    self.rememberSwitch.on = [[ZCSession sharedSession] onlineRemember];
    [self.rememberSwitch sizeToFit];
    [self.rememberCard addSubview:self.rememberSwitch];

    self.registerButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.registerButton.backgroundColor = [UIColor clearColor];
    self.registerButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
    self.registerButton.titleLabel.font = [UIFont systemFontOfSize:14.0];
    [self.registerButton setTitle:@"没有 ZeroID 账号？注册" forState:UIControlStateNormal];
    [self.registerButton setTitleColor:ZCPrimaryBlueColor() forState:UIControlStateNormal];
    [self.registerButton addTarget:self action:@selector(registerTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.scrollView addSubview:self.registerButton];

    self.forgotButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.forgotButton.backgroundColor = [UIColor clearColor];
    self.forgotButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
    self.forgotButton.titleLabel.font = [UIFont systemFontOfSize:14.0];
    [self.forgotButton setTitle:@"忘记密码？" forState:UIControlStateNormal];
    [self.forgotButton setTitleColor:ZCPrimaryBlueColor() forState:UIControlStateNormal];
    [self.forgotButton addTarget:self action:@selector(forgotPasswordTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.scrollView addSubview:self.forgotButton];

    self.hintLabel = [[UILabel alloc] init];
    self.hintLabel.backgroundColor = [UIColor clearColor];
    self.hintLabel.textColor = ZCMutedTextColor();
    self.hintLabel.font = [UIFont systemFontOfSize:11.0];
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.text = @"离线演示：仅在本机模拟，不会联网";
    [self.scrollView addSubview:self.hintLabel];

    self.offlineButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.offlineButton.backgroundColor = [UIColor clearColor];
    self.offlineButton.titleLabel.font = [UIFont systemFontOfSize:11.0];
    [self.offlineButton setTitle:@"离线演示模式" forState:UIControlStateNormal];
    [self.offlineButton setTitleColor:ZCColorFromHex(0x9A9EA5) forState:UIControlStateNormal];
    [self.offlineButton addTarget:self action:@selector(offlineToggleTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.scrollView addSubview:self.offlineButton];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    tap.cancelsTouchesInView = NO;
    tap.delegate = self;
    [self.scrollView addGestureRecognizer:tap];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidChange:)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];

    NSString *savedName = [[ZCSession sharedSession] onlineUsername];
    if (savedName.length > 0) {
        self.usernameField.text = savedName;
    }
    [self applyTheme];
    [self applyModeUI];
    ZCBootTrace(@"login_viewDidLoad_end");
}

- (void)applyTheme {
    self.view.backgroundColor = [UIColor clearColor];
    if (!self.qqBgView) {
        self.qqBgView = [[UIImageView alloc] initWithFrame:self.view.bounds];
        self.qqBgView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.view insertSubview:self.qqBgView atIndex:0];
    }
    self.qqBgView.frame = self.view.bounds;
    self.qqBgView.image = ZCQQSkinBackgroundImage();
    ZCApplyNavigationBarAppearance(self.topBar);
    self.titleLabel.textColor = ZCNavigationBarTitleColor();
    ZCApplyCardAppearance(self.formCard);
    ZCApplyCardAppearance(self.rememberCard);
    self.accountLabel.textColor = ZCTextColor();
    self.passwordLabel.textColor = ZCTextColor();
    self.rememberLabel.textColor = ZCTextColor();
    self.usernameField.textColor = ZCTextColor();
    self.passwordField.textColor = ZCTextColor();
    self.passwordDivider.backgroundColor = ZCSeparatorColor();
    [self.registerButton setTitleColor:ZCPrimaryBlueColor() forState:UIControlStateNormal];
    [self.forgotButton setTitleColor:ZCPrimaryBlueColor() forState:UIControlStateNormal];
    self.hintLabel.textColor = ZCMutedTextColor();
    [self.offlineButton setTitleColor:[ZCMutedTextColor() colorWithAlphaComponent:0.8] forState:UIControlStateNormal];
}

- (void)themeDidChange:(NSNotification *)notification {
    void (^apply)(void) = ^{
        [self applyTheme];
        [self layoutContent];
    };
    if ([NSThread isMainThread]) {
        apply();
    } else {
        dispatch_async(dispatch_get_main_queue(), apply);
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    ZCBootTrace(@"login_viewWillAppear");
    [super viewWillAppear:animated];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutContent];
    static BOOL loggedLayout = NO;
    if (!loggedLayout) {
        loggedLayout = YES;
        ZCBootTrace(@"login_viewDidLayoutSubviews_done");
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    ZCBootTrace(@"login_viewDidAppear");
}

- (void)layoutContent {
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    if (width <= 0 || height <= 0) {
        return;
    }
    // iOS 7+ 裸 root VC 的视图会延伸到状态栏下方，裸 UINavigationBar 需手动避开状态栏（iOS 5/6 窗口已在状态栏之下）。
    CGFloat topOffset = 0.0;
    if (ZCIsFlatStyle()) {
        CGRect statusFrame = [[UIApplication sharedApplication] statusBarFrame];
        topOffset = MIN(statusFrame.size.width, statusFrame.size.height);
    }
    self.topBar.frame = CGRectMake(0, topOffset, width, kZCLoginTopBarHeight);
    self.scrollView.frame = CGRectMake(0, topOffset + kZCLoginTopBarHeight, width, MAX(0.0, height - topOffset - kZCLoginTopBarHeight));

    CGFloat cardW = MIN(width - 28.0, 520.0);
    CGFloat cardX = floor((width - cardW) / 2.0);
    self.penguinImageView.frame = CGRectMake(floor((width - 108.0) / 2.0), 14.0, 108.0, 102.0);
    self.wordmarkImageView.frame = CGRectMake(floor((width - 124.0) / 2.0), 114.0, 124.0, 46.0);
    CGFloat y = 174.0;
    CGFloat cardH = self.onlineMode ? (kZCLoginRowHeight * 2.0) : kZCLoginRowHeight;
    self.formCard.frame = CGRectMake(cardX, y, cardW, cardH);

    self.accountRow.frame = CGRectMake(0, 0, cardW, kZCLoginRowHeight);
    self.accountLabel.frame = CGRectMake(16.0, 0, 52.0, kZCLoginRowHeight);
    self.usernameField.frame = CGRectMake(72.0, 0, cardW - 72.0 - 14.0, kZCLoginRowHeight);

    self.passwordRow.frame = CGRectMake(0, kZCLoginRowHeight, cardW, kZCLoginRowHeight);
    self.passwordLabel.frame = CGRectMake(16.0, 0, 52.0, kZCLoginRowHeight);
    self.passwordField.frame = CGRectMake(72.0, 0, cardW - 72.0 - 14.0, kZCLoginRowHeight);
    self.passwordDivider.frame = CGRectMake(0, kZCLoginRowHeight, cardW, 0.5);
    y += cardH + 14.0;

    CGSize switchSize = self.rememberSwitch.bounds.size;
    self.rememberCard.frame = CGRectMake(cardX, y, cardW, 48.0);
    self.rememberLabel.frame = CGRectMake(16.0, 0, cardW - 16.0 - switchSize.width - 24.0, 48.0);
    self.rememberSwitch.frame = CGRectMake(cardW - switchSize.width - 12.0,
                                           (48.0 - switchSize.height) / 2.0,
                                           switchSize.width,
                                           switchSize.height);
    if (self.onlineMode) {
        y += 48.0 + 10.0;
    }

    CGFloat linkW = MIN(240.0, cardW);
    CGFloat linkX = cardX + cardW - linkW;
    self.registerButton.frame = CGRectMake(linkX, y + 2.0, linkW, 26.0);
    self.forgotButton.frame = CGRectMake(linkX, y + 30.0, linkW, 26.0);
    if (self.onlineMode) {
        y += 62.0;
    }

    if (!self.onlineMode) {
        self.hintLabel.frame = CGRectMake(cardX, y + 16.0, cardW, 18.0);
        y += 16.0 + 18.0;
    }

    self.offlineButton.frame = CGRectMake(0, y + 30.0, width, 24.0);
    y += 30.0 + 24.0 + 24.0;

    self.scrollView.contentSize = CGSizeMake(width, MAX(y, self.scrollView.bounds.size.height));
}

- (void)applyModeUI {
    BOOL online = self.onlineMode;
    self.accountLabel.text = online ? @"帐号" : @"昵称";
    self.usernameField.placeholder = online ? @"ZeroID 用户名或邮箱" : @"输入昵称（1-20 个字符）";
    self.usernameField.returnKeyType = online ? UIReturnKeyNext : UIReturnKeyGo;
    self.passwordRow.hidden = !online;
    self.passwordDivider.hidden = !online;
    self.rememberCard.hidden = !online;
    self.registerButton.hidden = !online;
    self.forgotButton.hidden = !online;
    self.hintLabel.hidden = online;
    [self.loginButton setTitle:(online ? @"登录" : @"进入")];
    [self.offlineButton setTitle:(online ? @"离线演示模式" : @"返回在线登录") forState:UIControlStateNormal];
    self.scrollView.contentOffset = CGPointZero;
    [self layoutContent];
}

- (void)offlineToggleTapped {
    if (self.loggingIn) {
        return;
    }
    self.onlineMode = !self.onlineMode;
    [self applyModeUI];
}

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    UIView *view = touch.view;
    while (view) {
        if ([view isKindOfClass:[UIControl class]]) {
            return NO;
        }
        view = view.superview;
    }
    return YES;
}

- (void)registerTapped {
    [self openExternalURLString:kZCLoginRegisterURLString];
}

- (void)forgotPasswordTapped {
    [self openExternalURLString:kZCLoginForgotURLString];
}

- (void)openExternalURLString:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        return;
    }
    if (![[UIApplication sharedApplication] openURL:url]) {
        ZCShowAlert(@"无法打开", @"请检查设备是否支持打开网页");
    }
}

- (void)setControlsEnabled:(BOOL)enabled {
    self.usernameField.enabled = enabled;
    self.passwordField.enabled = enabled;
    self.rememberSwitch.enabled = enabled;
    self.loginButton.enabled = enabled;
    self.registerButton.enabled = enabled;
    self.forgotButton.enabled = enabled;
    self.offlineButton.enabled = enabled;
}

- (void)loginTapped {
    if (self.loggingIn) {
        return;
    }
    [self dismissKeyboard];
    NSString *username = [self.usernameField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *password = self.passwordField.text ?: @"";
    if (username.length == 0) {
        ZCShowAlert(@"提示", self.onlineMode ? @"请输入 ZeroID 用户名或邮箱" : @"请输入昵称");
        return;
    }
    if (self.onlineMode && password.length == 0) {
        ZCShowAlert(@"提示", @"请输入密码");
        return;
    }
    if (!self.onlineMode && username.length > 20) {
        ZCShowAlert(@"提示", @"昵称长度需为 1-20 个字符");
        return;
    }

    self.loggingIn = YES;
    [self setControlsEnabled:NO];
    [ZCHUD showWithText:(self.onlineMode ? @"正在登录…" : @"正在进入…")];

    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    if (self.onlineMode) {
        [[ZCChatClient sharedClient] loginOnlineWithUsername:username
                                                    password:password
                                                    remember:self.rememberSwitch.isOn
                                                  completion:^(NSError *error) {
            ZCLoginViewController *strongSelf = [weakSelf object];
            if (!strongSelf) {
                return;
            }
            strongSelf.loggingIn = NO;
            [ZCHUD hide];
            [strongSelf setControlsEnabled:YES];
            if (error) {
                ZCShowAlert(@"登录失败", ZCLoginErrorMessageForError(error));
            }
        }];
    } else {
        [[ZCChatClient sharedClient] loginOfflineWithUsername:username
                                                  completion:^(NSError *error) {
            ZCLoginViewController *strongSelf = [weakSelf object];
            if (!strongSelf) {
                return;
            }
            strongSelf.loggingIn = NO;
            [ZCHUD hide];
            [strongSelf setControlsEnabled:YES];
            if (error) {
                ZCShowAlert(@"登录失败", error.localizedDescription ?: @"无法进入离线演示");
            }
        }];
    }
}

#pragma mark - UITextFieldDelegate

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    self.activeField = textField;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (textField == self.usernameField) {
        if (self.onlineMode) {
            [self.passwordField becomeFirstResponder];
        } else {
            [self loginTapped];
        }
    } else {
        [self loginTapped];
    }
    return YES;
}

#pragma mark - Keyboard

- (void)keyboardWillShow:(NSNotification *)notification {
    NSValue *frameValue = notification.userInfo[UIKeyboardFrameEndUserInfoKey];
    CGRect keyboardFrame = CGRectZero;
    if ([frameValue isKindOfClass:[NSValue class]]) {
        [frameValue getValue:&keyboardFrame];
    }
    keyboardFrame = [self.view convertRect:keyboardFrame fromView:nil];
    CGFloat covered = MAX(0.0, self.view.bounds.size.height - CGRectGetMinY(keyboardFrame));
    self.keyboardHeight = (NSInteger)covered;
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration animations:^{
        UIEdgeInsets insets = UIEdgeInsetsMake(0, 0, covered + 12.0, 0);
        self.scrollView.contentInset = insets;
        self.scrollView.scrollIndicatorInsets = insets;
    }];
    UIView *target = self.activeField ?: self.formCard;
    CGRect rect = [target convertRect:target.bounds toView:self.scrollView];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self.scrollView scrollRectToVisible:CGRectInset(rect, 0, -40.0) animated:YES];
    });
}

- (void)keyboardWillHide:(NSNotification *)notification {
    self.keyboardHeight = 0;
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration animations:^{
        self.scrollView.contentInset = UIEdgeInsetsZero;
        self.scrollView.scrollIndicatorInsets = UIEdgeInsetsZero;
    }];
}

@end
