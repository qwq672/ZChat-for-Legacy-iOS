#import "ZCMiniAppEditViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCImageLoader.h"

@interface ZCMiniAppEditViewController () <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, copy) NSDictionary *appInfo;
@property (nonatomic, strong) UIButton *logoButton;
@property (nonatomic, strong) NSData *pendingLogoData;
@property (nonatomic, strong) UITextField *nameField;
@property (nonatomic, strong) UITextField *introField;
@property (nonatomic, strong) UISegmentedControl *kindControl;
@property (nonatomic, strong) UIImageView *htmlBackgroundView;
@property (nonatomic, strong) UITextView *htmlTextView;
@property (nonatomic, strong) UILabel *multiFileBanner;
@property (nonatomic, strong) UIBarButtonItem *saveButton;
@property (nonatomic, assign) BOOL multiFile;
@property (nonatomic, assign) BOOL saving;
@end

@implementation ZCMiniAppEditViewController

- (instancetype)initWithAppInfo:(NSDictionary *)appInfo {
    self = [super init];
    if (self) {
        self.hidesBottomBarWhenPushed = YES;
        self.appInfo = [appInfo isKindOfClass:[NSDictionary class]] ? appInfo : nil;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    BOOL editing = self.appInfo != nil;
    self.title = editing ? @"编辑小程序" : @"新建小程序";
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.saveButton = [[UIBarButtonItem alloc] initWithTitle:editing ? @"保存" : @"发布"
                                                       style:UIBarButtonItemStyleDone
                                                      target:self
                                                      action:@selector(saveTapped)];
    self.navigationItem.rightBarButtonItem = self.saveButton;

    CGFloat width = self.view.bounds.size.width;
    CGFloat y = 12.0;

    self.nameField = [self makeFieldWithFrame:CGRectMake(12.0, y, width - 24.0, 34.0) placeholder:@"名称"];
    [self.view addSubview:self.nameField];
    y += 44.0;

    self.introField = [self makeFieldWithFrame:CGRectMake(12.0, y, width - 24.0, 34.0) placeholder:@"简介（选填）"];
    [self.view addSubview:self.introField];
    y += 44.0;

    self.kindControl = [[UISegmentedControl alloc] initWithItems:@[@"小程序", @"小游戏"]];
    self.kindControl.frame = CGRectMake(12.0, y, width - 24.0, 30.0);
    self.kindControl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.kindControl.selectedSegmentIndex = 0;
    [self.view addSubview:self.kindControl];
    y += 40.0;

    self.logoButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    self.logoButton.frame = CGRectMake(12.0, y, width - 24.0, 34.0);
    self.logoButton.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.logoButton.titleLabel.font = [UIFont systemFontOfSize:14.0];
    NSString *logoTitle = ZCStringValue(self.appInfo[@"logo"]).length > 0 ? @"Logo 已上传（点击更换）" : @"设置小程序 Logo（选填）";
    [self.logoButton setTitle:logoTitle forState:UIControlStateNormal];
    [self.logoButton addTarget:self action:@selector(logoTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.logoButton];
    y += 44.0;

    self.multiFileBanner = [[UILabel alloc] initWithFrame:CGRectMake(12.0, y, width - 24.0, 34.0)];
    self.multiFileBanner.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.multiFileBanner.backgroundColor = ZCBannerBackgroundColor();
    self.multiFileBanner.textColor = ZCBannerTextColor();
    self.multiFileBanner.font = [UIFont systemFontOfSize:12.0];
    self.multiFileBanner.textAlignment = NSTextAlignmentCenter;
    self.multiFileBanner.numberOfLines = 2;
    self.multiFileBanner.text = @"多文件请前往网页端编辑（原生 TLS 问题）\n此处仅支持查看";
    self.multiFileBanner.layer.cornerRadius = 6.0;
    self.multiFileBanner.layer.masksToBounds = YES;
    self.multiFileBanner.hidden = YES;
    [self.view addSubview:self.multiFileBanner];
    y += 40.0;

    // HTML 代码区：iOS 5/6 用凹槽背景
    self.htmlBackgroundView = [[UIImageView alloc] initWithFrame:CGRectMake(12.0, y, width - 24.0, self.view.bounds.size.height - y - 12.0)];
    self.htmlBackgroundView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.htmlBackgroundView];

    self.htmlTextView = [[UITextView alloc] initWithFrame:CGRectInset(self.htmlBackgroundView.frame, 6.0, 4.0)];
    self.htmlTextView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.htmlTextView.font = [UIFont fontWithName:@"Menlo" size:12.0] ?: [UIFont systemFontOfSize:12.0];
    self.htmlTextView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.htmlTextView.autocorrectionType = UITextAutocorrectionTypeNo;
    [self.view addSubview:self.htmlTextView];

    // 预填列表项已有的信息
    self.nameField.text = ZCStringValue(self.appInfo[@"name"]);
    self.introField.text = ZCStringValue(self.appInfo[@"intro"]);
    if ([ZCStringValue(self.appInfo[@"kind"]) isEqualToString:@"game"]) {
        self.kindControl.selectedSegmentIndex = 1;
    }

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applyTheme)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [self applyTheme];

    if (editing) {
        [self loadDetail];
    } else {
        self.htmlTextView.text = @"<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"UTF-8\">\n<title></title>\n</head>\n<body>\n\n</body>\n</html>";
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UITextField *)makeFieldWithFrame:(CGRect)frame placeholder:(NSString *)placeholder {
    UITextField *field = [[UITextField alloc] initWithFrame:frame];
    field.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    field.placeholder = placeholder;
    field.font = [UIFont systemFontOfSize:15.0];
    field.borderStyle = UITextBorderStyleNone;
    field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8.0, 30.0)];
    field.leftViewMode = UITextFieldViewModeAlways;
    field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    if (ZCIsFlatStyle()) {
        field.backgroundColor = ZCSurfaceColor();
        field.layer.cornerRadius = 6.0;
        field.layer.borderWidth = 0.5;
        field.layer.borderColor = ZCSeparatorColor().CGColor;
    } else {
        field.background = ZCInsetFieldBackgroundImage();
    }
    return field;
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    self.nameField.textColor = ZCTextColor();
    self.introField.textColor = ZCTextColor();
    self.htmlTextView.textColor = ZCTextColor();
    self.multiFileBanner.backgroundColor = ZCBannerBackgroundColor();
    self.multiFileBanner.textColor = ZCBannerTextColor();
    if (ZCIsFlatStyle()) {
        self.htmlBackgroundView.hidden = YES;
        self.htmlTextView.backgroundColor = ZCSurfaceColor();
        self.nameField.backgroundColor = ZCSurfaceColor();
        self.introField.backgroundColor = ZCSurfaceColor();
        self.nameField.layer.borderColor = ZCSeparatorColor().CGColor;
        self.introField.layer.borderColor = ZCSeparatorColor().CGColor;
    } else {
        self.htmlBackgroundView.hidden = NO;
        self.htmlBackgroundView.image = ZCInsetFieldBackgroundImage();
        self.htmlTextView.backgroundColor = [UIColor clearColor];
    }
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
}

- (void)loadDetail {
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service || rid.length == 0) return;
    [ZCHUD showWithText:@"加载中…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service fetchMiniAppDetailWithRID:rid completion:^(NSDictionary *detail, NSError *error) {
        ZCMiniAppEditViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"加载失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        NSArray *files = [detail[@"files"] isKindOfClass:[NSArray class]] ? detail[@"files"] : @[];
        NSString *html = ZCStringValue(detail[@"html"]);
        if (files.count > 1 || (files.count > 0 && html.length == 0)) {
            // 多文件：仅查看，不提供编辑与上传
            strongSelf.multiFile = YES;
            strongSelf.multiFileBanner.hidden = NO;
            strongSelf.saveButton.enabled = NO;
            strongSelf.nameField.enabled = NO;
            strongSelf.introField.enabled = NO;
            strongSelf.kindControl.enabled = NO;
            strongSelf.htmlTextView.editable = NO;
            strongSelf.htmlTextView.text = @"（多文件小程序，代码请在网页端查看与编辑）";
            return;
        }
        if (html.length > 0) {
            strongSelf.htmlTextView.text = html;
        }
    }];
}

- (void)saveTapped {
    if (self.saving || self.multiFile) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) {
        ZCShowAlert(@"无法提交", @"当前未连接，请稍后重试");
        return;
    }
    NSString *kind = self.kindControl.selectedSegmentIndex == 1 ? @"game" : @"app";
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    self.saving = YES;
    self.saveButton.enabled = NO;
    [ZCHUD showWithText:rid.length > 0 ? @"保存中…" : @"发布中…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    ZCErrorCompletion done = ^(NSError *error) {
        ZCMiniAppEditViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        strongSelf.saving = NO;
        strongSelf.saveButton.enabled = !strongSelf.multiFile;
        if (error) {
            [ZCHUD hide];
            ZCShowAlert(@"提交失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        [ZCHUD showToastWithText:rid.length > 0 ? @"已保存" : @"发布成功"];
        if (strongSelf.onSaved) strongSelf.onSaved();
        [strongSelf.navigationController popViewControllerAnimated:YES];
    };
    if (rid.length > 0) {
        [service updateMiniAppWithRID:rid
                                 name:self.nameField.text
                                intro:self.introField.text
                                 kind:kind
                                 html:self.htmlTextView.text
                           completion:done];
    } else {
        [service publishMiniAppWithName:self.nameField.text
                                  intro:self.introField.text
                                   kind:kind
                                   html:self.htmlTextView.text
                                logoData:self.pendingLogoData
                             completion:done];
    }
}

- (void)logoTapped {
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
        ZCShowAlert(@"无法打开", @"当前设备不支持相册选图");
        return;
    }
    [self.view endEditing:YES];
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.delegate = self;
    picker.allowsEditing = YES;
    ZCPresentModalController(self, picker, YES);
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *image = [info objectForKey:UIImagePickerControllerEditedImage];
    if (!image) image = [info objectForKey:UIImagePickerControllerOriginalImage];
    NSData *jpeg = image ? [ZCImageLoader jpegDataForImage:image maxPixelSize:512.0 quality:0.85] : nil;
    NSString *rid = ZCStringValue(self.appInfo[@"rid"]);
    ZCDismissModalController(picker, YES, ^{
        if (jpeg.length == 0) {
            ZCShowAlert(@"上传失败", @"无法读取所选图片");
            return;
        }
        if (rid.length == 0) {
            self.pendingLogoData = jpeg;
            [self.logoButton setTitle:@"Logo 已选择（发布时上传）" forState:UIControlStateNormal];
            return;
        }
        id<ZCChatService> service = [ZCChatClient sharedClient].service;
        if (!service) { ZCShowAlert(@"上传失败", @"当前未连接"); return; }
        [ZCHUD showWithText:@"正在上传 Logo…"];
        [service uploadMiniAppLogoData:jpeg rid:rid completion:^(NSString *logoURL, NSError *error) {
            [ZCHUD hide];
            if (error) {
                ZCShowAlert(@"Logo 上传失败", error.localizedDescription ?: @"请稍后重试");
                return;
            }
            [self.logoButton setTitle:@"Logo 已上传（点击更换）" forState:UIControlStateNormal];
            [ZCHUD showToastWithText:@"Logo 已更新"];
        }];
    });
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    ZCDismissModalController(picker, YES, nil);
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    [self.view endEditing:YES];
}

@end
