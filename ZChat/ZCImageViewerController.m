#import "ZCImageViewerController.h"
#import "ZCImageLoader.h"
#import "ZCUI.h"
#import "ZCUtil.h"

@interface ZCImageViewerController () <UIScrollViewDelegate>
@property (nonatomic, copy) NSString *content;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, copy) NSString *viewerTitle;
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *hintLabel;
@end

@implementation ZCImageViewerController

- (instancetype)initWithContent:(NSString *)content title:(NSString *)title {
    self = [super init];
    if (self) {
        _content = [content copy];
        _viewerTitle = [title copy];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = self.viewerTitle.length > 0 ? self.viewerTitle : @"图片";
    self.view.backgroundColor = [UIColor blackColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                              style:UIBarButtonItemStyleBordered
                                                                             target:self
                                                                             action:@selector(closeTapped)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存"
                                                                             style:UIBarButtonItemStyleBordered
                                                                            target:self
                                                                            action:@selector(saveTapped)];

    self.scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.scrollView.backgroundColor = [UIColor blackColor];
    self.scrollView.delegate = self;
    self.scrollView.minimumZoomScale = 1.0;
    self.scrollView.maximumZoomScale = 4.0;
    self.scrollView.showsHorizontalScrollIndicator = NO;
    self.scrollView.showsVerticalScrollIndicator = NO;
    [self.view addSubview:self.scrollView];

    self.imageView = [[UIImageView alloc] initWithFrame:self.scrollView.bounds];
    self.imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.imageView.backgroundColor = [UIColor blackColor];
    self.imageView.contentMode = UIViewContentModeScaleAspectFit;
    self.imageView.userInteractionEnabled = YES;
    [self.scrollView addSubview:self.imageView];

    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(doubleTapped:)];
    doubleTap.numberOfTapsRequired = 2;
    [self.scrollView addGestureRecognizer:doubleTap];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeTapped)];
    [tap requireGestureRecognizerToFail:doubleTap];
    [self.scrollView addGestureRecognizer:tap];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    self.spinner.hidesWhenStopped = YES;
    self.spinner.center = CGPointMake(self.view.bounds.size.width / 2.0, self.view.bounds.size.height / 2.0);
    self.spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                                    UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [self.view addSubview:self.spinner];

    self.hintLabel = [[UILabel alloc] initWithFrame:CGRectMake(20.0, self.view.bounds.size.height - 64.0, self.view.bounds.size.width - 40.0, 24.0)];
    self.hintLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    self.hintLabel.backgroundColor = [UIColor clearColor];
    self.hintLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    self.hintLabel.font = [UIFont systemFontOfSize:12.0];
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.text = @"双指缩放 · 双击放大 · 轻点关闭";
    [self.view addSubview:self.hintLabel];

    [self loadImage];
}

- (void)loadImage {
    if (self.content.length == 0) {
        self.hintLabel.text = @"图片不可用";
        return;
    }
    [self.spinner startAnimating];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [[ZCImageLoader sharedLoader] loadImageForContent:self.content maxPixelSize:1600.0 completion:^(UIImage *image) {
        ZCImageViewerController *strongSelf = [weakSelf object];
        if (!strongSelf) {
            return;
        }
        [strongSelf.spinner stopAnimating];
        if (image) {
            strongSelf.imageView.alpha = 0.0;
            strongSelf.imageView.image = image;
            strongSelf.scrollView.contentSize = strongSelf.scrollView.bounds.size;
            [UIView animateWithDuration:0.22
                                  delay:0.0
                                options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                             animations:^{
                                 strongSelf.imageView.alpha = 1.0;
                             }
                             completion:nil];
        } else {
            strongSelf.hintLabel.text = @"图片加载失败";
        }
    }];
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    return self.imageView;
}

- (void)doubleTapped:(UITapGestureRecognizer *)gesture {
    if (!self.imageView.image) return;
    if (self.scrollView.zoomScale > 1.01) {
        [self.scrollView setZoomScale:1.0 animated:YES];
        return;
    }
    CGPoint point = [gesture locationInView:self.imageView];
    CGFloat scale = 2.5;
    CGFloat width = self.scrollView.bounds.size.width / scale;
    CGFloat height = self.scrollView.bounds.size.height / scale;
    CGRect zoomRect = CGRectMake(point.x - width / 2.0, point.y - height / 2.0, width, height);
    [self.scrollView zoomToRect:zoomRect animated:YES];
}

- (void)saveTapped {
    UIImage *image = self.imageView.image;
    if (!image) {
        [ZCHUD showToastWithText:@"图片还没加载好"];
        return;
    }
    UIImageWriteToSavedPhotosAlbum(image, self, @selector(image:didFinishSavingWithError:contextInfo:), NULL);
}

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo {
    if (error) {
        ZCShowAlert(@"保存失败", error.localizedDescription ?: @"请稍后重试");
    } else {
        [ZCHUD showToastWithText:@"已保存到相册"];
    }
}

- (void)closeTapped {
    if (self.navigationController && self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    if (self.navigationController) {
        ZCDismissModalController(self.navigationController, YES, nil);
    } else {
        ZCDismissModalController(self, YES, nil);
    }
}

@end
