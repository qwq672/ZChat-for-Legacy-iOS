#import "ZCJuboComposeViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"

@interface ZCJuboComposeViewController () <UITextViewDelegate>
@property (nonatomic, strong) UIImageView *fieldBackgroundView;
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UIBarButtonItem *publishButton;
@property (nonatomic, assign) BOOL publishing;
@end

@implementation ZCJuboComposeViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"发巨博";

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                                             style:UIBarButtonItemStyleBordered
                                                                            target:self
                                                                            action:@selector(cancelTapped)];
    self.publishButton = [[UIBarButtonItem alloc] initWithTitle:@"发布"
                                                          style:UIBarButtonItemStyleDone
                                                         target:self
                                                         action:@selector(publishTapped)];
    self.navigationItem.rightBarButtonItem = self.publishButton;

    // iOS 5/6：输入区域用凹槽背景图垫在 UITextView 下面；扁平系统保持纯色
    self.fieldBackgroundView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.fieldBackgroundView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.fieldBackgroundView];

    self.textView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.textView.font = [UIFont systemFontOfSize:16.0];
    self.textView.delegate = self;
    [self.view addSubview:self.textView];

    self.placeholderLabel = [[UILabel alloc] initWithFrame:CGRectMake(8.0, 8.0, 200.0, 24.0)];
    self.placeholderLabel.backgroundColor = [UIColor clearColor];
    self.placeholderLabel.font = [UIFont systemFontOfSize:16.0];
    self.placeholderLabel.text = @"写点什么…";
    [self.textView addSubview:self.placeholderLabel];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillChange:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillChange:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];

    [self applyTheme];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    self.fieldBackgroundView.frame = CGRectInset(bounds, 8.0, 8.0);
    self.textView.frame = CGRectInset(bounds, 14.0, 12.0);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.textView becomeFirstResponder];
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.textView.textColor = ZCTextColor();
    self.placeholderLabel.textColor = ZCMutedTextColor();
    if (ZCIsFlatStyle()) {
        self.fieldBackgroundView.hidden = YES;
        self.textView.backgroundColor = ZCSurfaceColor();
    } else {
        self.fieldBackgroundView.hidden = NO;
        self.fieldBackgroundView.image = ZCInsetFieldBackgroundImage();
        self.textView.backgroundColor = [UIColor clearColor];
    }
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
}

#pragma mark - Keyboard

- (void)keyboardWillChange:(NSNotification *)notification {
    // 只调 contentInset，让长文本能滚到键盘上方；布局交给系统
    NSValue *frameValue = notification.userInfo[UIKeyboardFrameEndUserInfoKey];
    CGRect keyboardFrame = CGRectZero;
    if ([frameValue isKindOfClass:[NSValue class]]) {
        [frameValue getValue:&keyboardFrame];
    }
    keyboardFrame = [self.view convertRect:keyboardFrame fromView:nil];
    CGFloat overlap = CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(keyboardFrame);
    CGFloat inset = MAX(0.0, overlap);
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration animations:^{
        self.textView.contentInset = UIEdgeInsetsMake(0, 0, inset, 0);
        self.textView.scrollIndicatorInsets = self.textView.contentInset;
    }];
}

#pragma mark - UITextViewDelegate

- (void)textViewDidChange:(UITextView *)textView {
    self.placeholderLabel.hidden = textView.text.length > 0;
}

#pragma mark - Actions

- (void)cancelTapped {
    if (self.publishing) return;
    [self.textView resignFirstResponder];
    [self dismissWithResult:NO];
}

- (void)publishTapped {
    if (self.publishing) return; // 防止连点重复发布
    NSString *text = [self.textView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (text.length == 0) {
        [ZCHUD showToastWithText:@"写点什么再发布"];
        return;
    }
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) {
        ZCShowAlert(@"无法发布", @"当前未连接，请稍后重试");
        return;
    }
    self.publishing = YES;
    self.publishButton.enabled = NO;
    [self.textView resignFirstResponder];
    [ZCHUD showWithText:@"发布中…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service postJuboContent:text completion:^(NSError *error) {
        ZCJuboComposeViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        if (error) {
            strongSelf.publishing = NO;
            strongSelf.publishButton.enabled = YES;
            [ZCHUD hide];
            ZCShowAlert(@"发布失败", error.localizedDescription ?: @"请稍后重试");
            [strongSelf.textView becomeFirstResponder];
            return;
        }
        [ZCHUD showToastWithText:@"已发布"];
        [strongSelf dismissWithResult:YES];
    }];
}

- (void)dismissWithResult:(BOOL)published {
    void (^completion)(BOOL) = self.completion;
    self.completion = nil;
    if ([self respondsToSelector:@selector(dismissViewControllerAnimated:completion:)]) {
        [self dismissViewControllerAnimated:YES completion:^{
            if (completion) completion(published);
        }];
    } else {
        [self dismissModalViewControllerAnimated:YES];
        if (completion) completion(published);
    }
}

@end
