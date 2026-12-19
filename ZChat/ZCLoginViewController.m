#import "ZCLoginViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCSession.h"
#import "ZCBootTrace.h"

@interface ZCLoginViewController () <UITextFieldDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIImageView *logoView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UISegmentedControl *modeControl;
@property (nonatomic, strong) UIView *formCard;
@property (nonatomic, strong) UITextField *usernameField;
@property (nonatomic, strong) UITextField *passwordField;
@property (nonatomic, strong) UIView *rememberRow;
@property (nonatomic, strong) UISwitch *rememberSwitch;
@property (nonatomic, strong) UIButton *loginButton;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, assign) BOOL onlineMode;
@property (nonatomic, assign) NSInteger keyboardHeight;
@property (nonatomic, weak) UITextField *activeField;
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

- (void)viewDidLoad {
    ZCBootTrace(@"login_viewDidLoad_begin");
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.view.backgroundColor = ZCColorFromHex(0xF4F6FA);

    self.scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.scrollView.backgroundColor = [UIColor clearColor];
    self.scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:self.scrollView];

    self.logoView = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"Icon-180.png"]];
    self.logoView.contentMode = UIViewContentModeScaleAspectFit;
    self.logoView.layer.cornerRadius = 18.0;
    self.logoView.layer.masksToBounds = YES;
    [self.scrollView addSubview:self.logoView];

    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.backgroundColor = [UIColor clearColor];
    self.titleLabel.textColor = ZCTextColor();
    self.titleLabel.font = [UIFont boldSystemFontOfSize:28.0];
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.titleLabel.text = @"ZChat";
    [self.scrollView addSubview:self.titleLabel];

    self.subtitleLabel = [[UILabel alloc] init];
    self.subtitleLabel.backgroundColor = [UIColor clearColor];
    self.subtitleLabel.textColor = ZCMutedTextColor();
    self.subtitleLabel.font = [UIFont systemFontOfSize:13.0];
    self.subtitleLabel.textAlignment = NSTextAlignmentCenter;
    self.subtitleLabel.text = @"经典 iOS 聊天客户端";
    [self.scrollView addSubview:self.subtitleLabel];

    self.modeControl = [[UISegmentedControl alloc] initWithItems:@[@"在线登录", @"离线演示"]];
    self.modeControl.segmentedControlStyle = UISegmentedControlStyleBar;
    self.modeControl.selectedSegmentIndex = 0;
    [self.modeControl addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.scrollView addSubview:self.modeControl];

    self.formCard = [[UIView alloc] init];
    self.formCard.backgroundColor = [UIColor whiteColor];
    self.formCard.layer.cornerRadius = 10.0;
    self.formCard.layer.borderColor = ZCColorFromHex(0xDDE2EA).CGColor;
    self.formCard.layer.borderWidth = 0.5;
    [self.scrollView addSubview:self.formCard];

    self.usernameField = [[UITextField alloc] init];
    self.usernameField.borderStyle = UITextBorderStyleRoundedRect;
    self.usernameField.font = [UIFont systemFontOfSize:16.0];
    self.usernameField.textColor = ZCTextColor();
    self.usernameField.placeholder = @"ZeroID 用户名或邮箱";
    self.usernameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.usernameField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.usernameField.returnKeyType = UIReturnKeyNext;
    self.usernameField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.usernameField.delegate = self;
    [self.formCard addSubview:self.usernameField];

    self.passwordField = [[UITextField alloc] init];
    self.passwordField.borderStyle = UITextBorderStyleRoundedRect;
    self.passwordField.font = [UIFont systemFontOfSize:16.0];
    self.passwordField.textColor = ZCTextColor();
    self.passwordField.placeholder = @"密码";
    self.passwordField.secureTextEntry = YES;
    self.passwordField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.passwordField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.passwordField.returnKeyType = UIReturnKeyGo;
    self.passwordField.delegate = self;
    [self.formCard addSubview:self.passwordField];

    self.rememberRow = [[UIView alloc] init];
    UILabel *rememberLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 200, 30)];
    rememberLabel.backgroundColor = [UIColor clearColor];
    rememberLabel.font = [UIFont systemFontOfSize:14.0];
    rememberLabel.textColor = ZCMutedTextColor();
    rememberLabel.text = @"记住登录状态（21 天）";
    [self.rememberRow addSubview:rememberLabel];
    self.rememberSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(0, 0, 51, 31)];
    self.rememberSwitch.on = [[ZCSession sharedSession] onlineRemember];
    [self.rememberRow addSubview:self.rememberSwitch];
    [self.formCard addSubview:self.rememberRow];

    self.loginButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.loginButton.backgroundColor = ZCPrimaryBlueColor();
    self.loginButton.layer.cornerRadius = 8.0;
    self.loginButton.titleLabel.font = [UIFont boldSystemFontOfSize:17.0];
    [self.loginButton setTitle:@"登录" forState:UIControlStateNormal];
    [self.loginButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.loginButton setTitleColor:[UIColor colorWithWhite:0.85 alpha:1.0] forState:UIControlStateHighlighted];
    [self.loginButton addTarget:self action:@selector(loginTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.scrollView addSubview:self.loginButton];

    self.hintLabel = [[UILabel alloc] init];
    self.hintLabel.backgroundColor = [UIColor clearColor];
    self.hintLabel.textColor = ZCMutedTextColor();
    self.hintLabel.font = [UIFont systemFontOfSize:12.0];
    self.hintLabel.numberOfLines = 0;
    [self.scrollView addSubview:self.hintLabel];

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

    NSString *savedName = [[ZCSession sharedSession] onlineUsername];
    if (savedName.length > 0) {
        self.usernameField.text = savedName;
    }
    [self applyModeUI];
    ZCBootTrace(@"login_viewDidLoad_end");
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    ZCBootTrace(@"login_viewWillAppear");
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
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
    if (width <= 0) {
        return;
    }
    self.scrollView.frame = self.view.bounds;

    CGFloat y = 34.0;
    CGFloat logoSize = 74.0;
    self.logoView.frame = CGRectMake((width - logoSize) / 2.0, y, logoSize, logoSize);
    y += logoSize + 8.0;

    self.titleLabel.frame = CGRectMake(0, y, width, 34.0);
    y += 34.0;
    self.subtitleLabel.frame = CGRectMake(0, y, width, 18.0);
    y += 18.0 + 20.0;

    self.modeControl.frame = CGRectMake(20.0, y, width - 40.0, 30.0);
    y += 30.0 + 14.0;

    CGFloat cardX = 16.0;
    CGFloat cardW = width - 32.0;
    CGFloat innerX = 14.0;
    CGFloat innerW = cardW - 28.0;
    CGFloat innerY = 14.0;

    self.formCard.frame = CGRectMake(cardX, y, cardW, 0); // height set below
    self.usernameField.frame = CGRectMake(innerX, innerY, innerW, 40.0);
    innerY += 40.0 + 10.0;
    if (self.onlineMode) {
        self.passwordField.hidden = NO;
        self.rememberRow.hidden = NO;
        self.passwordField.frame = CGRectMake(innerX, innerY, innerW, 40.0);
        innerY += 40.0 + 8.0;
        self.rememberRow.frame = CGRectMake(innerX, innerY, innerW, 32.0);
        UILabel *rememberLabel = nil;
        for (UIView *sub in self.rememberRow.subviews) {
            if ([sub isKindOfClass:[UILabel class]]) {
                rememberLabel = (UILabel *)sub;
                break;
            }
        }
        rememberLabel.frame = CGRectMake(0, 0, innerW - 60.0, 32.0);
        self.rememberSwitch.frame = CGRectMake(innerW - 51.0, 1.0, 51.0, 31.0);
        innerY += 32.0 + 6.0;
    } else {
        self.passwordField.hidden = YES;
        self.rememberRow.hidden = YES;
        innerY += 4.0;
    }
    self.formCard.frame = CGRectMake(cardX, y, cardW, innerY);
    y += innerY + 16.0;

    self.loginButton.frame = CGRectMake(16.0, y, width - 32.0, 44.0);
    y += 44.0 + 12.0;

    NSString *hint = self.onlineMode
        ? @"使用 ZChat 官方账号登录（ZeroID）。密码只用于本次登录，不会保存在本机；没有账号请先到 zchat.appdoge.cn 注册。"
        : @"离线演示不需要密码，输入昵称即可进入。联系人、消息和刷新都在本机模拟，不会联网。";
    self.hintLabel.text = hint;
    CGSize hintSize = [hint sizeWithFont:self.hintLabel.font
                       constrainedToSize:CGSizeMake(width - 48.0, CGFLOAT_MAX)
                           lineBreakMode:NSLineBreakByWordWrapping];
    CGFloat hintHeight = ceil(hintSize.height);
    self.hintLabel.frame = CGRectMake(24.0, y, width - 48.0, hintHeight);
    y += hintHeight + 30.0;

    self.scrollView.contentSize = CGSizeMake(width, y);
}

- (void)applyModeUI {
    self.usernameField.placeholder = self.onlineMode ? @"ZeroID 用户名或邮箱" : @"昵称（1-20 个字符）";
    [self.loginButton setTitle:(self.onlineMode ? @"登录" : @"进入离线演示") forState:UIControlStateNormal];
    self.scrollView.contentOffset = CGPointZero;
    [self layoutContent];
}

- (void)modeChanged:(UISegmentedControl *)sender {
    self.onlineMode = (sender.selectedSegmentIndex == 0);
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

- (void)setControlsEnabled:(BOOL)enabled {
    self.modeControl.enabled = enabled;
    self.usernameField.enabled = enabled;
    self.passwordField.enabled = enabled;
    self.rememberSwitch.enabled = enabled;
    self.loginButton.enabled = enabled;
    self.loginButton.alpha = enabled ? 1.0 : 0.6;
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

    __weak ZCLoginViewController *weakSelf = self;
    if (self.onlineMode) {
        [[ZCChatClient sharedClient] loginOnlineWithUsername:username
                                                    password:password
                                                    remember:self.rememberSwitch.isOn
                                                  completion:^(NSError *error) {
            ZCLoginViewController *strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            strongSelf.loggingIn = NO;
            [ZCHUD hide];
            [strongSelf setControlsEnabled:YES];
            if (error) {
                ZCShowAlert(@"登录失败", error.localizedDescription ?: @"登录失败，请稍后重试");
            }
        }];
    } else {
        [[ZCChatClient sharedClient] loginOfflineWithUsername:username
                                                  completion:^(NSError *error) {
            ZCLoginViewController *strongSelf = weakSelf;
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
    CGRect keyboardFrame = [notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    keyboardFrame = [self.view convertRect:keyboardFrame fromView:nil];
    CGFloat covered = MAX(0.0, self.view.bounds.size.height - CGRectGetMinY(keyboardFrame));
    self.keyboardHeight = (NSInteger)covered;
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration animations:^{
        UIEdgeInsets insets = UIEdgeInsetsMake(0, 0, covered + 12.0, 0);
        self.scrollView.contentInset = insets;
        self.scrollView.scrollIndicatorInsets = insets;
    }];
    UIView *target = self.activeField ?: self.loginButton;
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
