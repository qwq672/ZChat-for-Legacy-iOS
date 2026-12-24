#import "ZCQQSkinPickerViewController.h"
#import "ZCUI.h"
#import "ZCQQTheme.h"

@interface ZCQQSkinPickerViewController ()
@property (nonatomic, strong) UIImageView *previewImageView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UIPickerView *pickerView;
@property (nonatomic, strong) UIButton *applyButton;
@property (nonatomic, assign) NSInteger selectedSkin;
@end

@implementation ZCQQSkinPickerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = @"QQ 皮肤";
    self.selectedSkin = ZCQQCurrentSkin();
    self.view.backgroundColor = [UIColor colorWithWhite:0.94 alpha:1.0];

    self.previewImageView = [[UIImageView alloc] init];
    self.previewImageView.contentMode = UIViewContentModeScaleToFill;
    self.previewImageView.layer.cornerRadius = 8.0;
    self.previewImageView.layer.masksToBounds = YES;
    self.previewImageView.layer.borderWidth = 1.0;
    self.previewImageView.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.18].CGColor;
    [self.view addSubview:self.previewImageView];

    self.nameLabel = [[UILabel alloc] init];
    self.nameLabel.backgroundColor = [UIColor clearColor];
    self.nameLabel.textAlignment = NSTextAlignmentCenter;
    self.nameLabel.font = [UIFont boldSystemFontOfSize:15.0];
    self.nameLabel.textColor = ZCTextColor();
    [self.view addSubview:self.nameLabel];

    self.pickerView = [[UIPickerView alloc] initWithFrame:CGRectZero];
    self.pickerView.dataSource = self;
    self.pickerView.delegate = self;
    self.pickerView.showsSelectionIndicator = YES;
    [self.pickerView selectRow:self.selectedSkin inComponent:0 animated:NO];
    [self.view addSubview:self.pickerView];

    self.applyButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.applyButton.titleLabel.font = [UIFont boldSystemFontOfSize:16.0];
    [self.applyButton setTitle:@"使用此主题" forState:UIControlStateNormal];
    [self.applyButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.applyButton setBackgroundImage:ZCQQBlueButtonBackgroundImage() forState:UIControlStateNormal];
    [self.applyButton addTarget:self action:@selector(applyTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.applyButton];

    [self updatePreview];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self layoutContent];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutContent];
}

- (void)layoutContent {
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    if (width <= 0 || height <= 0) return;
    self.previewImageView.frame = CGRectMake(20.0, 18.0, width - 40.0, 150.0);
    self.nameLabel.frame = CGRectMake(20.0, 174.0, width - 40.0, 22.0);
    CGFloat pickerY = 204.0;
    CGFloat pickerH = MIN(216.0, height - pickerY - 82.0);
    if (pickerH < 130.0) pickerH = 130.0;
    self.pickerView.frame = CGRectMake(0.0, pickerY, width, pickerH);
    self.applyButton.frame = CGRectMake(28.0, MIN(height - 64.0, pickerY + pickerH + 14.0), width - 56.0, 44.0);
}

- (void)updatePreview {
    self.previewImageView.image = ZCQQSkinBackgroundImageForIndex(self.selectedSkin);
    self.nameLabel.text = ZCQQSkinName(self.selectedSkin);
}

- (void)applyTapped {
    ZCSetQQCurrentSkin(self.selectedSkin);
    [self.navigationController popViewControllerAnimated:YES];
}

- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)pickerView {
    return 1;
}

- (NSInteger)pickerView:(UIPickerView *)pickerView numberOfRowsInComponent:(NSInteger)component {
    return 5;
}

- (CGFloat)pickerView:(UIPickerView *)pickerView rowHeightForComponent:(NSInteger)component {
    return 50.0;
}

- (UIView *)pickerView:(UIPickerView *)pickerView viewForRow:(NSInteger)row forComponent:(NSInteger)component reusingView:(UIView *)view {
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 240.0, 50.0)];
    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(15.0, 0.0, 210.0, 50.0)];
    iv.contentMode = UIViewContentModeScaleToFill;
    iv.image = ZCQQSkinThumbImage(row);
    [container addSubview:iv];
    return container;
}

- (void)pickerView:(UIPickerView *)pickerView didSelectRow:(NSInteger)row inComponent:(NSInteger)component {
    self.selectedSkin = row;
    [self updatePreview];
}

@end
