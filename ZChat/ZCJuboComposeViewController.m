#import "ZCJuboComposeViewController.h"
#import "ZCChatClient.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCImageLoader.h"
#import <QuartzCore/QuartzCore.h>

@interface ZCJuboComposeViewController () <UITextViewDelegate, UIActionSheetDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) UIImageView *fieldBackgroundView;
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UIBarButtonItem *publishButton;
@property (nonatomic, strong) UIView *previewBox;
@property (nonatomic, strong) UIImageView *previewImageView;
@property (nonatomic, strong) UIButton *removeImageButton;
@property (nonatomic, copy) NSString *uploadedImageURL;
@property (nonatomic, assign) BOOL uploadingImage;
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

    self.fieldBackgroundView = [[UIImageView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:self.fieldBackgroundView];

    self.textView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.textView.font = [UIFont systemFontOfSize:16.0];
    self.textView.delegate = self;
    [self.view addSubview:self.textView];

    self.placeholderLabel = [[UILabel alloc] initWithFrame:CGRectMake(8.0, 8.0, 200.0, 24.0)];
    self.placeholderLabel.backgroundColor = [UIColor clearColor];
    self.placeholderLabel.font = [UIFont systemFontOfSize:16.0];
    self.placeholderLabel.text = @"写点什么，或者加张图片…";
    [self.textView addSubview:self.placeholderLabel];

    self.previewBox = [[UIView alloc] initWithFrame:CGRectZero];
    self.previewBox.hidden = YES;
    [self.view addSubview:self.previewBox];
    self.previewImageView = [[UIImageView alloc] initWithFrame:CGRectMake(0.0, 0.0, 88.0, 88.0)];
    self.previewImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.previewImageView.clipsToBounds = YES;
    self.previewImageView.layer.cornerRadius = 6.0;
    self.previewImageView.layer.borderWidth = 1.0;
    self.previewImageView.layer.borderColor = [[UIColor colorWithWhite:1.0 alpha:0.85] CGColor];
    [self.previewBox addSubview:self.previewImageView];
    self.removeImageButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.removeImageButton.frame = CGRectMake(74.0, -8.0, 30.0, 30.0);
    [self.removeImageButton setTitle:@"×" forState:UIControlStateNormal];
    [self.removeImageButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.removeImageButton.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
    self.removeImageButton.layer.cornerRadius = 15.0;
    self.removeImageButton.layer.masksToBounds = YES;
    [self.removeImageButton addTarget:self action:@selector(removeImageTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.previewBox addSubview:self.removeImageButton];

    // 键盘上方附件条：原生支持 inputAccessoryView（iOS 3.2+）
    UIToolbar *accessory = [[UIToolbar alloc] initWithFrame:CGRectMake(0.0, 0.0, 320.0, 44.0)];
    UIBarButtonItem *imageItem = [[UIBarButtonItem alloc] initWithTitle:@"添加图片"
                                                                  style:UIBarButtonItemStyleBordered
                                                                 target:self
                                                                 action:@selector(chooseImageTapped)];
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:NULL];
    [accessory setItems:@[imageItem, flex]];
    self.textView.inputAccessoryView = accessory;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillChange:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillChange:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillChange:)
                                                 name:ZCKeyboardWillChangeFrameNotificationName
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
    BOOL hasPreview = !self.previewBox.hidden;
    CGFloat topInset = hasPreview ? 104.0 : 18.0;
    self.fieldBackgroundView.frame = CGRectMake(10.0, hasPreview ? 96.0 : 10.0, MAX(10.0, bounds.size.width - 20.0), MAX(10.0, bounds.size.height - (hasPreview ? 106.0 : 20.0)));
    self.textView.frame = CGRectMake(18.0, topInset, MAX(10.0, bounds.size.width - 36.0), MAX(10.0, bounds.size.height - topInset - 14.0));
    self.previewBox.frame = CGRectMake(16.0, 10.0, 100.0, 92.0);
    self.textView.layer.cornerRadius = 6.0;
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
        self.fieldBackgroundView.image = ZCSkeuoCardBackgroundImage();
        self.textView.backgroundColor = [UIColor clearColor];
    }
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
}

#pragma mark - Keyboard

- (void)keyboardWillChange:(NSNotification *)notification {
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

#pragma mark - Image attach

- (void)chooseImageTapped {
    [self.textView resignFirstResponder];
    BOOL hasCamera = [UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera];
    UIActionSheet *sheet = hasCamera
        ? [[UIActionSheet alloc] initWithTitle:@"添加图片" delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil otherButtonTitles:@"拍照", @"从相册选择", nil]
        : [[UIActionSheet alloc] initWithTitle:@"添加图片" delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil otherButtonTitles:@"从相册选择", nil];
    sheet.tag = 910;
    ZCShowActionSheet(sheet, self.view);
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (actionSheet.tag != 910 || buttonIndex == actionSheet.cancelButtonIndex) return;
    BOOL hasCamera = [UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera];
    BOOL useCamera = hasCamera && buttonIndex == 0;
    UIImagePickerControllerSourceType sourceType = useCamera ? UIImagePickerControllerSourceTypeCamera : UIImagePickerControllerSourceTypePhotoLibrary;
    if (![UIImagePickerController isSourceTypeAvailable:sourceType]) return;
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = sourceType;
    picker.delegate = self;
    picker.allowsEditing = NO;
    ZCPresentModalController(self, picker, YES);
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *image = [info objectForKey:UIImagePickerControllerEditedImage] ?: [info objectForKey:UIImagePickerControllerOriginalImage];
    ZCDismissModalController(picker, YES, nil);
    if (!image) return;
    id<ZCChatService> service = [ZCChatClient sharedClient].service;
    if (!service) return;
    self.uploadingImage = YES;
    self.uploadedImageURL = nil;
    self.previewImageView.image = image;
    self.previewBox.hidden = NO;
    [self setNeedsLayoutAndRedraw];
    [ZCHUD showWithText:@"上传图片…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSData *jpeg = [ZCImageLoader jpegDataForImage:image maxPixelSize:1280.0 quality:0.78];
            dispatch_async(dispatch_get_main_queue(), ^{
                ZCJuboComposeViewController *strongSelf = [weakSelf object];
                if (!strongSelf) return;
                if (jpeg.length == 0) {
                    [strongSelf resetFailedUpload];
                    ZCShowAlert(@"上传失败", @"无法读取所选图片");
                    return;
                }
                [service uploadJuboImageData:jpeg completion:^(NSString *imageURL, NSError *error) {
                    ZCJuboComposeViewController *innerSelf = [weakSelf object];
                    if (!innerSelf) return;
                    if (error || imageURL.length == 0) {
                        [innerSelf resetFailedUpload];
                        ZCShowAlert(@"上传失败", error.localizedDescription ?: @"图片上传失败");
                        return;
                    }
                    innerSelf.uploadingImage = NO;
                    innerSelf.uploadedImageURL = imageURL;
                    [ZCHUD showToastWithText:@"图片已上传"];
                }];
            });
        }
    });
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    ZCDismissModalController(picker, YES, ^{ [self setNeedsLayoutAndRedraw]; });
}

- (void)resetFailedUpload {
    self.uploadingImage = NO;
    self.uploadedImageURL = nil;
    self.previewImageView.image = nil;
    self.previewBox.hidden = YES;
    [ZCHUD hide];
    [self setNeedsLayoutAndRedraw];
    [self.textView becomeFirstResponder];
}

- (void)removeImageTapped {
    if (self.uploadingImage) return;
    self.uploadedImageURL = nil;
    self.previewImageView.image = nil;
    self.previewBox.hidden = YES;
    [self setNeedsLayoutAndRedraw];
}

- (void)setNeedsLayoutAndRedraw {
    if ([self respondsToSelector:@selector(view)]) {
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
    }
}

#pragma mark - Actions

- (void)cancelTapped {
    if (self.publishing || self.uploadingImage) return;
    [self.textView resignFirstResponder];
    [self dismissWithResult:NO];
}

- (void)publishTapped {
    if (self.publishing) return;
    if (self.uploadingImage) {
        [ZCHUD showToastWithText:@"图片上传中，请稍候"];
        return;
    }
    NSString *text = [self.textView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *imageURL = self.uploadedImageURL ?: @"";
    if (text.length == 0 && imageURL.length == 0) {
        [ZCHUD showToastWithText:@"写点什么，或者加张图片"];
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
    NSArray *images = imageURL.length > 0 ? @[imageURL] : @[];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service postJuboContent:text images:images completion:^(NSError *error) {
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
