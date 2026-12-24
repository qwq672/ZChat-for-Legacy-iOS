#import "ZCLegacyTextInputAlertView.h"
#import "ZCUI.h"
#import "ZCUtil.h"

@interface ZCLegacyTextInputAlertView () <UITextFieldDelegate>
@property (nonatomic, copy) NSString *zcTitleText;
@property (nonatomic, copy) NSString *zcMessageText;
@property (nonatomic, copy) NSString *zcCancelTitle;
@property (nonatomic, copy) NSString *zcOtherTitle;
@property (nonatomic, assign) NSInteger zcStyle;
@property (nonatomic, strong) UITextField *zcTextField;
@property (nonatomic, strong) UIView *zcOverlay;
@property (nonatomic, strong) UIView *zcCard;
@property (nonatomic, assign) CGFloat zcCardCenterY;
@property (nonatomic, assign) BOOL zcLegacyShown;
@end

static NSMutableSet *ZCLegacyVisibleAlerts(void) {
    static NSMutableSet *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSMutableSet set];
    });
    return set;
}

static BOOL ZCLegacySystemSupportsTextInputAlert(void) {
    return [[UIAlertView class] instancesRespondToSelector:@selector(setAlertViewStyle:)];
}

@implementation ZCLegacyTextInputAlertView

- (id)initWithTitle:(NSString *)title
            message:(NSString *)message
           delegate:(id)delegate
  cancelButtonTitle:(NSString *)cancelButtonTitle
  otherButtonTitles:(NSString *)otherButtonTitles, ... {
    self = [super initWithTitle:title
                        message:message
                       delegate:delegate
              cancelButtonTitle:cancelButtonTitle
              otherButtonTitles:otherButtonTitles, nil];
    if (self) {
        _zcTitleText = [title copy];
        _zcMessageText = [message copy];
        _zcCancelTitle = [cancelButtonTitle copy];
        _zcOtherTitle = [otherButtonTitles copy];
        _zcStyle = 0;
    }
    return self;
}

- (void)setAlertViewStyle:(UIAlertViewStyle)alertViewStyle {
    if (ZCLegacySystemSupportsTextInputAlert()) {
        [super setAlertViewStyle:alertViewStyle];
    } else {
        self.zcStyle = (NSInteger)alertViewStyle;
    }
}

- (UIAlertViewStyle)alertViewStyle {
    if (ZCLegacySystemSupportsTextInputAlert()) {
        return [super alertViewStyle];
    }
    return (UIAlertViewStyle)self.zcStyle;
}

- (NSInteger)cancelButtonIndex {
    if (ZCLegacySystemSupportsTextInputAlert()) {
        return [super cancelButtonIndex];
    }
    return self.zcCancelTitle.length > 0 ? 0 : -1;
}

- (UITextField *)textFieldAtIndex:(NSInteger)textFieldIndex {
    if (ZCLegacySystemSupportsTextInputAlert()) {
        return [super textFieldAtIndex:textFieldIndex];
    }
    if (textFieldIndex != 0) {
        return nil;
    }
    if (!self.zcTextField) {
        UITextField *field = [[UITextField alloc] initWithFrame:CGRectZero];
        field.borderStyle = UITextBorderStyleRoundedRect;
        field.font = [UIFont systemFontOfSize:15.0];
        field.backgroundColor = [UIColor whiteColor];
        field.textColor = [UIColor blackColor];
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.returnKeyType = UIReturnKeyDone;
        field.delegate = self;
        self.zcTextField = field;
    }
    return self.zcTextField;
}

- (void)show {
    if (ZCLegacySystemSupportsTextInputAlert()) {
        [super show];
        return;
    }
    [self showLegacyOverlay];
}

- (void)showLegacyOverlay {
    if (self.zcLegacyShown) {
        return;
    }
    UIWindow *window = [UIApplication sharedApplication].keyWindow;
    if (!window) {
        return;
    }
    self.zcLegacyShown = YES;
    @synchronized ([ZCLegacyTextInputAlertView class]) {
        [ZCLegacyVisibleAlerts() addObject:self];
    }

    UIView *overlay = [[UIView alloc] initWithFrame:window.bounds];
    overlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.38];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.zcOverlay = overlay;

    CGFloat cardW = MIN(300.0, window.bounds.size.width - 32.0);
    CGFloat padding = 16.0;
    CGFloat y = 16.0;

    UILabel *titleLabel = nil;
    if (self.zcTitleText.length > 0) {
        titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(padding, y, cardW - padding * 2.0, 22.0)];
        titleLabel.backgroundColor = [UIColor clearColor];
        titleLabel.textColor = ZCTextColor();
        titleLabel.font = [UIFont boldSystemFontOfSize:17.0];
        titleLabel.textAlignment = NSTextAlignmentCenter;
        titleLabel.text = self.zcTitleText;
        y += 26.0;
    }

    UILabel *messageLabel = nil;
    if (self.zcMessageText.length > 0) {
        UIFont *messageFont = [UIFont systemFontOfSize:13.0];
        CGSize maxSize = CGSizeMake(cardW - padding * 2.0, 120.0);
        CGSize size = [self.zcMessageText sizeWithFont:messageFont
                                     constrainedToSize:maxSize
                                         lineBreakMode:NSLineBreakByWordWrapping];
        CGFloat messageHeight = MAX(18.0, ceil(size.height));
        messageLabel = [[UILabel alloc] initWithFrame:CGRectMake(padding, y, cardW - padding * 2.0, messageHeight)];
        messageLabel.backgroundColor = [UIColor clearColor];
        messageLabel.textColor = ZCMutedTextColor();
        messageLabel.font = messageFont;
        messageLabel.numberOfLines = 0;
        messageLabel.textAlignment = NSTextAlignmentCenter;
        messageLabel.text = self.zcMessageText;
        y += messageHeight + 10.0;
    }

    UITextField *field = [self textFieldAtIndex:0];
    field.frame = CGRectMake(padding, y, cardW - padding * 2.0, 32.0);
    y += 32.0 + 14.0;

    BOOL hasCancel = self.zcCancelTitle.length > 0;
    CGFloat buttonH = 36.0;
    UIButton *cancelButton = nil;
    UIButton *confirmButton = nil;
    if (hasCancel) {
        CGFloat gap = 10.0;
        CGFloat buttonW = floor((cardW - padding * 2.0 - gap) / 2.0);
        cancelButton = [UIButton buttonWithType:UIButtonTypeCustom];
        cancelButton.frame = CGRectMake(padding, y, buttonW, buttonH);
        cancelButton.backgroundColor = ZCIsDarkModeEnabled() ? ZCColorFromHex(0x3A3A3C) : ZCColorFromHex(0xE9EBEF);
        cancelButton.layer.cornerRadius = 7.0;
        [cancelButton setTitle:self.zcCancelTitle forState:UIControlStateNormal];
        [cancelButton setTitleColor:ZCTextColor() forState:UIControlStateNormal];
        cancelButton.titleLabel.font = [UIFont systemFontOfSize:15.0];
        [cancelButton addTarget:self action:@selector(zcCancelTapped) forControlEvents:UIControlEventTouchUpInside];
        confirmButton = [UIButton buttonWithType:UIButtonTypeCustom];
        confirmButton.frame = CGRectMake(padding + buttonW + gap, y, buttonW, buttonH);
        confirmButton.backgroundColor = ZCPrimaryBlueColor();
        confirmButton.layer.cornerRadius = 7.0;
        [confirmButton setTitle:(self.zcOtherTitle.length > 0 ? self.zcOtherTitle : @"确定") forState:UIControlStateNormal];
        [confirmButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        confirmButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        [confirmButton addTarget:self action:@selector(zcConfirmTapped) forControlEvents:UIControlEventTouchUpInside];
    } else {
        confirmButton = [UIButton buttonWithType:UIButtonTypeCustom];
        confirmButton.frame = CGRectMake(padding, y, cardW - padding * 2.0, buttonH);
        confirmButton.backgroundColor = ZCPrimaryBlueColor();
        confirmButton.layer.cornerRadius = 7.0;
        [confirmButton setTitle:(self.zcOtherTitle.length > 0 ? self.zcOtherTitle : @"确定") forState:UIControlStateNormal];
        [confirmButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        confirmButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        [confirmButton addTarget:self action:@selector(zcConfirmTapped) forControlEvents:UIControlEventTouchUpInside];
    }
    y += buttonH + 16.0;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(floor((window.bounds.size.width - cardW) / 2.0),
                                                             floor((window.bounds.size.height - y) / 2.0),
                                                             cardW,
                                                             y)];
    ZCApplyCardAppearance(card);
    if (titleLabel) [card addSubview:titleLabel];
    if (messageLabel) [card addSubview:messageLabel];
    [card addSubview:field];
    if (cancelButton) [card addSubview:cancelButton];
    if (confirmButton) [card addSubview:confirmButton];
    [overlay addSubview:card];
    [window addSubview:overlay];
    self.zcCard = card;
    self.zcCardCenterY = card.center.y;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(zcKeyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(zcKeyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(zcKeyboardWillShow:)
                                                 name:ZCKeyboardWillChangeFrameNotificationName
                                               object:nil];
    [field becomeFirstResponder];
}

- (void)zcKeyboardWillShow:(NSNotification *)notification {
    if (!self.zcCard || !self.zcOverlay) {
        return;
    }
    NSValue *frameValue = notification.userInfo[UIKeyboardFrameEndUserInfoKey];
    CGRect keyboardFrame = CGRectZero;
    if ([frameValue isKindOfClass:[NSValue class]]) {
        [frameValue getValue:&keyboardFrame];
    }
    CGRect keyboardInWindow = [self.zcOverlay convertRect:keyboardFrame fromView:nil];
    CGFloat cardHeight = self.zcCard.bounds.size.height;
    CGFloat originalTop = self.zcCardCenterY - cardHeight / 2.0;
    CGFloat keyboardTop = CGRectGetMinY(keyboardInWindow);
    CGFloat shift = MAX(0.0, originalTop + cardHeight + 12.0 - keyboardTop);
    CGFloat duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    if (duration <= 0.0) duration = 0.25;
    [UIView animateWithDuration:duration animations:^{
        self.zcCard.center = CGPointMake(self.zcCard.center.x, self.zcCardCenterY - shift);
    }];
}

- (void)zcKeyboardWillHide:(NSNotification *)notification {
    if (!self.zcCard) {
        return;
    }
    CGFloat duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    if (duration <= 0.0) duration = 0.25;
    [UIView animateWithDuration:duration animations:^{
        self.zcCard.center = CGPointMake(self.zcCard.center.x, self.zcCardCenterY);
    }];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self zcConfirmTapped];
    return YES;
}

- (void)zcCancelTapped {
    [self finishLegacyWithButtonIndex:(self.zcCancelTitle.length > 0 ? 0 : 1)];
}

- (void)zcConfirmTapped {
    [self finishLegacyWithButtonIndex:(self.zcCancelTitle.length > 0 ? 1 : 0)];
}

- (void)finishLegacyWithButtonIndex:(NSInteger)buttonIndex {
    if (!self.zcLegacyShown) {
        return;
    }
    self.zcLegacyShown = NO;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.zcTextField resignFirstResponder];
    UIView *overlay = self.zcOverlay;
    self.zcOverlay = nil;
    self.zcCard = nil;
    [overlay removeFromSuperview];

    id<UIAlertViewDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(alertView:willDismissWithButtonIndex:)]) {
        [delegate alertView:self willDismissWithButtonIndex:buttonIndex];
    }
    if ([delegate respondsToSelector:@selector(alertView:clickedButtonAtIndex:)]) {
        [delegate alertView:self clickedButtonAtIndex:buttonIndex];
    }
    if ([delegate respondsToSelector:@selector(alertView:didDismissWithButtonIndex:)]) {
        [delegate alertView:self didDismissWithButtonIndex:buttonIndex];
    }
    @synchronized ([ZCLegacyTextInputAlertView class]) {
        [ZCLegacyVisibleAlerts() removeObject:self];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
