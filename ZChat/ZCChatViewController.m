#import "ZCChatViewController.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCChatClient.h"
#import "ZCSession.h"
#import "ZCStore.h"
#import "ZCMessageCell.h"
#import "ZCImageLoader.h"
#import "ZCHTTPClient.h"
#import "ZCImageViewerController.h"
#import "ZCFriendInfoViewController.h"
#import "ZCGroupInfoViewController.h"
#import "ZCPullRefreshHeader.h"
#import "ZCAppDogePickerViewController.h"
#import "ZCJuboDetailViewController.h"
#import "ZCMiniAppRunnerViewController.h"
#import <AVFoundation/AVFoundation.h>
#import "ZCBootTrace.h"

static const NSInteger kZCActionSheetTagImageSource = 1;
static const NSInteger kZCActionSheetTagMore = 2;
static const NSInteger kZCActionSheetTagAvatarSource = 3;
static const NSInteger kZCActionSheetTagMessage = 4;
static const NSInteger kZCActionSheetTagGroupInvite = 5;
static const NSInteger kZCActionSheetTagReportReason = 6;
static const NSInteger kZCActionSheetTagConfirmChatDelete = 7;
static const NSInteger kZCActionSheetTagChatDeleteCard = 8;
static const CGFloat kZCAttachmentFunctionPanelHeight = 70.0;
static const CGFloat kZCAttachmentEmojiPanelHeight = 176.0;
static const CGFloat kZCAttachmentVoicePanelHeight = 150.0;

// Rounded artwork keeps the button's outer shadow visible; a rectangular
// gradient clipped by masksToBounds would also clip the restrained blue glow.
static UIImage *ZCChatRoundedGradientImage(unsigned int topHex,
                                           unsigned int bottomHex,
                                           CGSize size,
                                           CGFloat radius) {
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    UIImage *gradient = ZCGlossyGradientImage(topHex, bottomHex, size.height);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0.0, 0.0, size.width, size.height)
                                                    cornerRadius:radius];
    [path addClip];
    [gradient drawInRect:CGRectMake(0.0, 0.0, size.width, size.height)];
    UIImage *result = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return result;
}

typedef NS_ENUM(NSInteger, ZCPickerPurpose) {
    ZCPickerPurposeSendImage = 0,
    ZCPickerPurposeUserAvatar,
    ZCPickerPurposeGroupAvatar
};

@interface ZCChatViewController () <UITableViewDataSource, UITableViewDelegate, UITextViewDelegate, UIActionSheetDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate, ZCMessageCellActionDelegate, AVAudioRecorderDelegate, AVAudioPlayerDelegate>
@property (nonatomic, strong) ZCMessage *pendingActionMessage;
@property (nonatomic, copy) NSString *pendingChatDeleteCardMessageID;
@property (nonatomic, strong) UIView *memberPanel;
@property (nonatomic, strong) UITextField *memberSearchField;
@property (nonatomic, strong) UITableView *memberTableView;
@property (nonatomic, strong) NSArray *groupMembers;
@property (nonatomic, strong) NSArray *filteredGroupMembers;
@property (nonatomic, assign) BOOL memberPanelVisible;
@property (nonatomic, assign) BOOL memberPanelDismissed;
@property (nonatomic, assign) BOOL memberPanelLoading;
@property (nonatomic, copy) NSString *peerID;
@property (nonatomic, copy) NSString *peerName;
// 单聊对端头像缓存：避免每个 cell 都线性扫描全部联系人
@property (nonatomic, copy) NSString *peerAvatarPath;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) ZCPullRefreshHeader *historyHeader;
@property (nonatomic, assign) BOOL loadingHistory;
@property (nonatomic, assign) BOOL hasMoreHistory;
@property (nonatomic, strong) UIView *inputBar;
@property (nonatomic, strong) UIView *inputTopLine;
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, strong) UIImageView *textFieldBackgroundView;
@property (nonatomic, strong) UIImageView *inputBarBackgroundView;
@property (nonatomic, strong) UILabel *inputPlaceholderLabel;
@property (nonatomic, strong) UIButton *plusButton;
@property (nonatomic, strong) UIButton *imageButton;
@property (nonatomic, strong) UIButton *emojiButton;
@property (nonatomic, strong) UIButton *voiceButton;
@property (nonatomic, strong) UIButton *appDogeButton;
@property (nonatomic, strong) UIButton *sendButton;
@property (nonatomic, strong) UIView *attachmentPanel;
@property (nonatomic, strong) UIImageView *attachmentPanelBackgroundView;
@property (nonatomic, strong) UIView *attachmentTopLine;
@property (nonatomic, strong) UIView *emojiPanel;
@property (nonatomic, strong) UIView *voicePanel;
@property (nonatomic, strong) UILabel *voiceStatusLabel;
@property (nonatomic, strong) UIButton *voiceHoldButton;
@property (nonatomic, strong) AVAudioRecorder *voiceRecorder;
@property (nonatomic, strong) NSDate *voiceStartedAt;
@property (nonatomic, copy) NSString *voiceRecordingPath;
@property (nonatomic, strong) NSTimer *voiceTimer;
@property (nonatomic, assign) BOOL voiceTouchActive;
// 录音收尾：等 audioRecorderDidFinishRecording: 回调后再读文件上传，避免 m4a 尚未写完
@property (nonatomic, assign) BOOL voiceStopInProgress;
@property (nonatomic, assign) BOOL voicePendingSend;
@property (nonatomic, assign) NSTimeInterval voicePendingElapsed;
// 语音播放（接收到的语音消息与自己发出的语音）
@property (nonatomic, strong) AVAudioPlayer *voicePlayer;
@property (nonatomic, copy) NSString *voicePlayingMessageID;
@property (nonatomic, copy) NSString *voiceLoadingMessageID;
@property (nonatomic, strong) NSArray *emojiChoices;
@property (nonatomic, assign) BOOL attachmentPanelVisible;
@property (nonatomic, assign) BOOL emojiPanelVisible;
@property (nonatomic, assign) BOOL voicePanelVisible;
@property (nonatomic, assign) BOOL imageFlowActive;
@property (nonatomic, assign) BOOL textFieldCapsule;
@property (nonatomic, strong) UIView *bannerView;
@property (nonatomic, strong) UILabel *bannerLabel;
@property (nonatomic, strong) UIActivityIndicatorView *loadingView;
@property (nonatomic, strong) UIBarButtonItem *refreshButton;
@property (nonatomic, strong) UIBarButtonItem *moreButton;
@property (nonatomic, strong) UIBarButtonItem *infoButton;
@property (nonatomic, assign) NSInteger pickerPurpose;
@property (nonatomic, strong) NSArray *messages;
@property (nonatomic, assign) CGFloat keyboardHeight;
@property (nonatomic, assign) BOOL refreshing;
@property (nonatomic, assign) BOOL refreshingByUser;
@property (nonatomic, assign) BOOL initialLoadStarted;
@property (nonatomic, assign) BOOL initialLoadFinished;
@property (nonatomic, assign) BOOL needsSessionOnlineSync;
@property (nonatomic, assign) BOOL messageReloadScheduled;
@property (nonatomic, strong) NSCache *rowHeightCache;
@property (nonatomic, strong) NSDictionary *pendingInviteCard;
@property (nonatomic, copy) NSString *reportMessageID;
@property (nonatomic, strong) NSMutableSet *voiceTranscodeAttempted;
@property (nonatomic, assign) BOOL voiceTranscodeInFlight;
@property (nonatomic, copy) NSString *voiceSourceRawURL;
@property (nonatomic, copy) NSString *voiceSourceMessageID;
@end

@implementation ZCChatViewController

- (instancetype)initWithPeerID:(NSString *)peerID peerName:(NSString *)peerName {
    self = [super init];
    if (self) {
        _peerID = [peerID copy];
        _peerName = [peerName copy];
        _messages = @[];
        _rowHeightCache = [[NSCache alloc] init];
        _rowHeightCache.countLimit = 1000;
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    ZCConfigureViewControllerForBars(self);
    self.title = self.peerName.length > 0 ? self.peerName : self.peerID;
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.infoButton = [[UIBarButtonItem alloc] initWithTitle:@"信息"
                                                       style:UIBarButtonItemStyleBordered
                                                      target:self
                                                      action:@selector(infoTapped)];
    self.navigationItem.rightBarButtonItem = self.infoButton;

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.allowsSelection = NO;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tableViewTapped:)];
    tap.cancelsTouchesInView = NO;
    [self.tableView addGestureRecognizer:tap];
    [self.view addSubview:self.tableView];

    self.hasMoreHistory = YES;
    self.historyHeader = [[ZCPullRefreshHeader alloc] initWithScrollView:self.tableView];
    self.historyHeader.idleTitle = @"下拉加载更早消息";
    self.historyHeader.readyTitle = @"松开加载更早消息";
    self.historyHeader.loadingTitle = @"正在加载历史消息…";
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    self.historyHeader.action = ^{
        [[weakSelf object] loadOlderMessages];
    };

    self.bannerView = [[UIView alloc] initWithFrame:CGRectZero];
    self.bannerView.backgroundColor = ZCBannerBackgroundColor();
    self.bannerView.hidden = YES;
    self.bannerLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.bannerLabel.backgroundColor = [UIColor clearColor];
    self.bannerLabel.textColor = ZCBannerTextColor();
    self.bannerLabel.font = [UIFont systemFontOfSize:11.0];
    self.bannerLabel.textAlignment = NSTextAlignmentCenter;
    self.bannerLabel.text = @"连接已断开，正在重连…（可点右上角刷新）";
    [self.bannerView addSubview:self.bannerLabel];
    self.voiceTranscodeAttempted = [NSMutableSet set];
    [self.view addSubview:self.bannerView];

    self.loadingView = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    self.loadingView.hidesWhenStopped = YES;
    [self.view addSubview:self.loadingView];

    self.inputBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.inputBar.backgroundColor = ZCInputBarColor();
    self.inputTopLine = [[UIView alloc] initWithFrame:CGRectZero];
    self.inputTopLine.backgroundColor = ZCSeparatorColor();
    [self.inputBar addSubview:self.inputTopLine];

    // 拉伸背景图而非 pattern 平铺，避免输入栏变高后出现横向接缝
    self.inputBarBackgroundView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.inputBarBackgroundView.contentMode = UIViewContentModeScaleToFill;
    [self.inputBar insertSubview:self.inputBarBackgroundView atIndex:0];

    // 多行输入框：iOS 5/6 用凹槽背景图垫底，扁平系统用描边圆角
    self.textFieldBackgroundView = [[UIImageView alloc] initWithFrame:CGRectZero];
    [self.inputBar addSubview:self.textFieldBackgroundView];

    self.textView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.textView.backgroundColor = [UIColor clearColor];
    self.textView.font = [UIFont systemFontOfSize:15.0];
    self.textView.textColor = ZCTextColor();
    self.textView.returnKeyType = UIReturnKeyDefault; // 回车即换行，发送走按钮
    self.textView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.textView.autocorrectionType = UITextAutocorrectionTypeNo;
    self.textView.delegate = self;
    self.textView.scrollEnabled = NO;
    self.textView.showsVerticalScrollIndicator = NO;
    self.textView.clipsToBounds = YES;
    self.textView.contentInset = UIEdgeInsetsZero;
    if ([self.textView respondsToSelector:@selector(setTextContainerInset:)]) {
        self.textView.textContainerInset = UIEdgeInsetsMake(4.0, 0.0, 4.0, 0.0);
    }
    [self.inputBar addSubview:self.textView];

    self.inputPlaceholderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.inputPlaceholderLabel.backgroundColor = [UIColor clearColor];
    self.inputPlaceholderLabel.font = self.textView.font;
    self.inputPlaceholderLabel.textAlignment = NSTextAlignmentLeft;
    self.inputPlaceholderLabel.textColor = ZCMutedTextColor();
    self.inputPlaceholderLabel.text = @"说点什么…";
    self.inputPlaceholderLabel.userInteractionEnabled = NO;
    [self.inputBar addSubview:self.inputPlaceholderLabel];

    self.plusButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.plusButton.backgroundColor = ZCSurfaceColor();
    self.plusButton.layer.cornerRadius = 16.0;
    self.plusButton.layer.borderWidth = 0.5;
    self.plusButton.layer.borderColor = ZCSeparatorColor().CGColor;
    self.plusButton.imageView.contentMode = UIViewContentModeScaleAspectFit;
    self.plusButton.imageEdgeInsets = UIEdgeInsetsMake(5.0, 5.0, 5.0, 5.0);
    self.plusButton.accessibilityLabel = @"更多发送功能";
    [self.plusButton addTarget:self action:@selector(plusButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [self attachPressAnimationToButton:self.plusButton];
    [self.inputBar addSubview:self.plusButton];

    self.sendButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.sendButton.layer.cornerRadius = 6.0;
    self.sendButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
    [self.sendButton setTitle:@"发送" forState:UIControlStateNormal];
    [self.sendButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.sendButton addTarget:self action:@selector(sendTapped) forControlEvents:UIControlEventTouchUpInside];
    [self attachPressAnimationToButton:self.sendButton];
    [self.inputBar addSubview:self.sendButton];
    [self updateSendButtonState];
    [self setupAttachmentPanel];
    [self.view addSubview:self.inputBar];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(messagesDidChange:)
                                                 name:ZCServiceMessagesDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(connectionDidChange:)
                                                 name:ZCServiceConnectionDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(connectionDidChange:)
                                                 name:ZCServiceMuteStateDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(connectionDidChange:)
                                                 name:ZCServiceContactsDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
    // iPad 上旋转屏幕、拆分/浮动键盘时只发键盘形态变化通知，补监听以免输入栏停留在旧高度。
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillShow:)
                                                 name:ZCKeyboardWillChangeFrameNotificationName
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidChange:)
                                                 name:ZCThemeDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(storeDidLoad:)
                                                 name:ZCStoreDidLoadNotification
                                               object:nil];

    [self setupMemberPanel];

    [self applyTheme];
    [self restoreDraft];
    [self layoutContent];
    [self reloadMessagesFromStore];
    [self updateConnectionBanner];
    ZCEventTrace(@"chat_view_did_load_done");
}

- (void)attachPressAnimationToButton:(UIButton *)button {
    [button addTarget:self action:@selector(buttonPressDown:) forControlEvents:UIControlEventTouchDown];
    [button addTarget:self
               action:@selector(buttonPressUp:)
     forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside |
                      UIControlEventTouchCancel | UIControlEventTouchDragExit];
}

- (void)buttonPressDown:(UIButton *)sender {
    // 不用 transform 缩放按钮本体：模型层 frame 会立即缩小，导致点在边缘的手指触发 TouchUpOutside 而丢点击。
    // 改为透明度过渡反馈，保持触摸命中区域不变。
    [UIView animateWithDuration:0.09
                          delay:0.0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut
                     animations:^{
                         sender.alpha = 0.65;
                     }
                     completion:nil];
}

- (void)buttonPressUp:(UIButton *)sender {
    if (sender == self.sendButton) {
        [self updateSendButtonState];
        return;
    }
    [UIView animateWithDuration:0.2
                          delay:0.0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut
                     animations:^{
                         sender.alpha = 1.0;
                     }
                     completion:nil];
}

- (UIButton *)attachmentButtonWithTitle:(NSString *)title
                                 action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.imageView.contentMode = UIViewContentModeScaleAspectFit;
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    button.adjustsImageWhenHighlighted = NO;
    // 只保留图标：原文字改作无障碍标签，视觉上更干净
    button.accessibilityLabel = title;
    if (action) {
        [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    }
    [self attachPressAnimationToButton:button];
    return button;
}

- (void)setupAttachmentPanel {
    self.attachmentPanel = [[UIView alloc] initWithFrame:CGRectZero];
    self.attachmentPanel.hidden = YES;
    self.attachmentPanel.clipsToBounds = YES;
    // iOS 6 拟物：功能面板也铺金属渐变底图，与输入栏保持一体感
    self.attachmentPanelBackgroundView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.attachmentPanelBackgroundView.contentMode = UIViewContentModeScaleToFill;
    [self.attachmentPanel addSubview:self.attachmentPanelBackgroundView];
    self.attachmentTopLine = [[UIView alloc] initWithFrame:CGRectZero];
    [self.attachmentPanel addSubview:self.attachmentTopLine];

    self.emojiButton = [self attachmentButtonWithTitle:@"表情" action:@selector(emojiButtonTapped)];
    self.imageButton = [self attachmentButtonWithTitle:@"图片" action:@selector(imageButtonTapped)];
    self.voiceButton = [self attachmentButtonWithTitle:@"语音" action:@selector(voiceButtonTapped)];
    self.appDogeButton = [self attachmentButtonWithTitle:@"AppDoge" action:@selector(appDogeButtonTapped)];
    self.voiceButton.accessibilityHint = @"打开按住说话面板，最长十五秒";
    self.appDogeButton.accessibilityHint = @"搜索并发送 AppDoge 软件卡片";
    [self.attachmentPanel addSubview:self.emojiButton];
    [self.attachmentPanel addSubview:self.imageButton];
    [self.attachmentPanel addSubview:self.voiceButton];
    [self.attachmentPanel addSubview:self.appDogeButton];

    self.emojiPanel = [[UIView alloc] initWithFrame:CGRectZero];
    self.emojiPanel.hidden = YES;
    [self.attachmentPanel addSubview:self.emojiPanel];
    self.emojiChoices = @[@"😀", @"😃", @"😄", @"😁", @"😊", @"😍", @"😘", @"😎",
                          @"😢", @"😭", @"😡", @"👍", @"👎", @"👏", @"🙏", @"❤️"];
    [self.emojiChoices enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.tag = (NSInteger)idx;
        button.titleLabel.font = [UIFont systemFontOfSize:24.0];
        [button setTitle:obj forState:UIControlStateNormal];
        button.accessibilityLabel = [NSString stringWithFormat:@"插入表情 %@", obj];
        [button addTarget:self action:@selector(emojiChoiceTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self attachPressAnimationToButton:button];
        [self.emojiPanel addSubview:button];
    }];

    self.voicePanel = [[UIView alloc] initWithFrame:CGRectZero];
    self.voicePanel.hidden = YES;
    self.voiceStatusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.voiceStatusLabel.backgroundColor = [UIColor clearColor];
    self.voiceStatusLabel.font = [UIFont systemFontOfSize:12.0];
    self.voiceStatusLabel.textAlignment = NSTextAlignmentCenter;
    self.voiceStatusLabel.text = @"按住说话，松开发送，最长 15 秒";
    [self.voicePanel addSubview:self.voiceStatusLabel];
    self.voiceHoldButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.voiceHoldButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
    self.voiceHoldButton.layer.cornerRadius = 7.0;
    [self.voiceHoldButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.voiceHoldButton setTitle:@"按住 说话" forState:UIControlStateNormal];
    [self.voiceHoldButton addTarget:self action:@selector(voiceHoldBegan) forControlEvents:UIControlEventTouchDown];
    [self.voiceHoldButton addTarget:self action:@selector(voiceHoldEnded) forControlEvents:UIControlEventTouchUpInside];
    [self.voiceHoldButton addTarget:self action:@selector(voiceHoldCancelled)
                   forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    [self.voicePanel addSubview:self.voiceHoldButton];
    [self.attachmentPanel addSubview:self.voicePanel];
    [self.inputBar addSubview:self.attachmentPanel];
}

- (void)setIconGlowForButton:(UIButton *)button selected:(BOOL)selected {
    button.layer.shadowColor = selected ? ZCPrimaryBlueColor().CGColor : [UIColor blackColor].CGColor;
    button.layer.shadowOpacity = selected ? 0.38f : 0.16f;
    button.layer.shadowRadius = selected ? 4.0 : 1.0;
    button.layer.shadowOffset = CGSizeMake(0.0, 1.0);
    button.layer.masksToBounds = NO;
}

- (void)updateAttachmentPanelAppearance {
    UIColor *normalColor = ZCTextColor();
    UIColor *selectedColor = ZCPrimaryBlueColor();
    [self.plusButton setImage:ZCTintedImage([UIImage imageNamed:@"chat_plus"],
                                            self.attachmentPanelVisible ? selectedColor : normalColor)
                     forState:UIControlStateNormal];
    [self.emojiButton setImage:ZCTintedImage([UIImage imageNamed:@"chat_emoji"],
                                             self.emojiPanelVisible ? selectedColor : normalColor)
                      forState:UIControlStateNormal];
    [self.imageButton setImage:ZCTintedImage([UIImage imageNamed:@"chat_image"],
                                             self.imageFlowActive ? selectedColor : normalColor)
                      forState:UIControlStateNormal];
    [self.voiceButton setImage:ZCTintedImage([UIImage imageNamed:@"chat_voice"],
                                             self.voicePanelVisible ? selectedColor : normalColor)
                      forState:UIControlStateNormal];
    [self.appDogeButton setImage:ZCTintedImage([UIImage imageNamed:@"chat_appdoge"], normalColor)
                        forState:UIControlStateNormal];
    self.voiceButton.alpha = 1.0;
    self.appDogeButton.alpha = 1.0;
    [self setIconGlowForButton:self.plusButton selected:self.attachmentPanelVisible];
    [self setIconGlowForButton:self.emojiButton selected:self.emojiPanelVisible];
    [self setIconGlowForButton:self.imageButton selected:self.imageFlowActive];
    [self setIconGlowForButton:self.voiceButton selected:self.voicePanelVisible];
    [self setIconGlowForButton:self.appDogeButton selected:NO];

    // 功能按钮：iOS 6 及以下用经典 3D 渐变圆角按钮；扁平系统保持简洁透明
    NSArray *featureButtons = @[self.emojiButton, self.imageButton, self.voiceButton, self.appDogeButton];
    if (ZCIsFlatStyle()) {
        for (UIButton *button in featureButtons) {
            [button setBackgroundImage:nil forState:UIControlStateNormal];
            [button setBackgroundImage:nil forState:UIControlStateHighlighted];
            button.backgroundColor = [UIColor clearColor];
            button.layer.borderWidth = 0.0;
            button.layer.cornerRadius = 0.0;
        }
    } else {
        BOOL dark = ZCIsDarkModeEnabled();
        unsigned int base = dark ? 0x4A4A4F : 0xEDF0F5;
        CGSize buttonSize = CGSizeMake(48.0, 48.0);
        UIImage *normalBg = ZCChatRoundedGradientImage(ZCShadedHex(base, 22),
                                                       ZCShadedHex(base, -22),
                                                       buttonSize, 12.0);
        UIImage *pressedBg = ZCChatRoundedGradientImage(ZCShadedHex(base, -8),
                                                        ZCShadedHex(base, -40),
                                                        buttonSize, 12.0);
        for (UIButton *button in featureButtons) {
            [button setBackgroundImage:normalBg forState:UIControlStateNormal];
            [button setBackgroundImage:pressedBg forState:UIControlStateHighlighted];
            button.backgroundColor = [UIColor clearColor];
            button.layer.cornerRadius = 12.0;
            button.layer.borderWidth = 0.5;
            button.layer.borderColor = ZCColorFromHex(ZCShadedHex(base, -55)).CGColor;
        }
    }
}

- (void)setAttachmentPanelVisible:(BOOL)visible
                     emojiVisible:(BOOL)emojiVisible
                         animated:(BOOL)animated {
    [self setAttachmentPanelVisible:visible emojiVisible:emojiVisible voiceVisible:NO animated:animated];
}

- (void)setAttachmentPanelVisible:(BOOL)visible
                     emojiVisible:(BOOL)emojiVisible
                     voiceVisible:(BOOL)voiceVisible
                         animated:(BOOL)animated {
    BOOL keepVoice = visible && voiceVisible;
    if (!keepVoice && self.voiceRecorder && !self.voiceStopInProgress) [self discardVoiceRecording];
    self.voiceTouchActive = NO;
    self.attachmentPanelVisible = visible;
    self.emojiPanelVisible = visible && emojiVisible;
    self.voicePanelVisible = keepVoice;
    self.emojiPanel.hidden = !self.emojiPanelVisible;
    self.voicePanel.hidden = !self.voicePanelVisible;
    [self updateAttachmentPanelAppearance];
    void (^changes)(void) = ^{
        [self layoutContent];
    };
    if (animated) {
        // 收起时先保持面板可见，等高度收缩动画结束再 hidden，避免“瞬间消失 + 列表硬跳”。
        if (visible) {
            self.attachmentPanel.hidden = NO;
        }
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        [UIView animateWithDuration:0.20
                              delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:changes
                         completion:^(BOOL finished) {
                             ZCChatViewController *strongSelf = [weakSelf object];
                             if (strongSelf && !strongSelf.attachmentPanelVisible) {
                                 strongSelf.attachmentPanel.hidden = YES;
                             }
                         }];
    } else {
        self.attachmentPanel.hidden = !visible;
        changes();
    }
}

- (void)plusButtonTapped {
    BOOL show = !self.attachmentPanelVisible;
    if (show) {
        // The panel takes the keyboard's place; it never stacks on top of it.
        [self.view endEditing:YES];
    }
    [self setAttachmentPanelVisible:show emojiVisible:NO animated:YES];
}

- (void)emojiButtonTapped {
    [self setAttachmentPanelVisible:YES emojiVisible:!self.emojiPanelVisible animated:YES];
}

- (void)voiceButtonTapped {
    BOOL show = !self.voicePanelVisible;
    [self stopVoicePlayback];
    [self.view endEditing:YES];
    [self setAttachmentPanelVisible:YES emojiVisible:NO voiceVisible:show animated:YES];
}

- (void)appDogeButtonTapped {
    if ([self offlineSendBlocked]) return;
    [self setAttachmentPanelVisible:NO emojiVisible:NO animated:NO];
    ZCAppDogePickerViewController *picker = [[ZCAppDogePickerViewController alloc] initWithPeerID:self.peerID];
    [self.navigationController pushViewController:picker animated:YES];
}

- (NSString *)newVoiceRecordingPath {
    NSArray *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *cache = caches.count > 0 ? [caches objectAtIndex:0] : NSTemporaryDirectory();
    NSString *directory = [cache stringByAppendingPathComponent:@"ZChatVoice"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *name = [NSString stringWithFormat:@"voice-%.0f-%u.m4a", [[NSDate date] timeIntervalSince1970] * 1000.0, (unsigned int)arc4random()];
    return [directory stringByAppendingPathComponent:name];
}

- (BOOL)setAudioSessionCategory:(NSString *)category options:(NSUInteger)options {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    NSError *error = nil;
    BOOL ok = NO;
    if ([session respondsToSelector:@selector(setCategory:withOptions:error:)]) {
        ok = [session setCategory:category withOptions:(AVAudioSessionCategoryOptions)options error:&error];
    } else {
        ok = [session setCategory:category error:&error];
    }
    if (!ok) {
        return NO;
    }
    return [session setActive:YES error:&error];
}

- (void)startVoiceRecordingNow {
    if (self.voiceRecorder || !self.voiceTouchActive) return;
    [self stopVoicePlayback];
    NSError *error = nil;
    // 用 PlayAndRecord（默认扬声器）：既能收音，也允许录音结束后直接试听；
    // 老系统不支持带 options 的接口时退回普通录音类别。
    BOOL sessionOK = [self setAudioSessionCategory:AVAudioSessionCategoryPlayAndRecord
                                           options:(NSUInteger)AVAudioSessionCategoryOptionDefaultToSpeaker];
    if (!sessionOK) {
        sessionOK = [self setAudioSessionCategory:AVAudioSessionCategoryRecord options:0];
    }
    if (!sessionOK) {
        self.voiceTouchActive = NO;
        ZCShowAlert(@"无法录音", @"无法启用录音会话，请稍后重试");
        return;
    }
    NSString *path = [self newVoiceRecordingPath];
    NSDictionary *settings = @{AVFormatIDKey: @(kAudioFormatMPEG4AAC),
                               AVSampleRateKey: @44100.0,
                               AVNumberOfChannelsKey: @1,
                               AVEncoderBitRateKey: @64000,
                               AVEncoderAudioQualityKey: @(AVAudioQualityHigh)};
    AVAudioRecorder *recorder = [[AVAudioRecorder alloc] initWithURL:[NSURL fileURLWithPath:path] settings:settings error:&error];
    recorder.delegate = self;
    if (error || !recorder || ![recorder prepareToRecord] || ![recorder record]) {
        [[AVAudioSession sharedInstance] setActive:NO error:NULL];
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        self.voiceTouchActive = NO;
        ZCShowAlert(@"无法录音", error.localizedDescription ?: @"当前设备无法创建 AAC 录音");
        return;
    }
    self.voiceRecorder = recorder;
    self.voiceRecordingPath = path;
    self.voiceStartedAt = [NSDate date];
    self.voiceStatusLabel.text = @"0.0 / 15 秒";
    [self.voiceHoldButton setTitle:@"松开发送" forState:UIControlStateNormal];
    self.voiceTimer = [NSTimer timerWithTimeInterval:0.1 target:self selector:@selector(voiceTimerFired:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.voiceTimer forMode:NSRunLoopCommonModes];
}

#pragma mark - Voice playback

- (void)refreshVoiceStatesInVisibleCells {
    for (NSIndexPath *indexPath in [self.tableView indexPathsForVisibleRows]) {
        if ((NSUInteger)indexPath.row >= self.messages.count) continue;
        ZCMessage *message = self.messages[(NSUInteger)indexPath.row];
        if (!ZCIsVoiceMessage(message.msgType, message.text)) continue;
        UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
        if (![cell isKindOfClass:[ZCMessageCell class]]) continue;
        [(ZCMessageCell *)cell updateVoicePlaybackState:[self voicePlaybackStateForMessage:message]];
    }
}

- (NSInteger)voicePlaybackStateForMessage:(ZCMessage *)message {
    if (self.voicePlayingMessageID && [self.voicePlayingMessageID isEqualToString:message.messageID]) {
        return 2;
    }
    if (self.voiceLoadingMessageID && [self.voiceLoadingMessageID isEqualToString:message.messageID]) {
        return 1;
    }
    return 0;
}

- (void)stopVoicePlayback {
    AVAudioPlayer *player = self.voicePlayer;
    self.voicePlayer = nil;
    self.voicePlayingMessageID = nil;
    self.voiceLoadingMessageID = nil;
    if (player) {
        player.delegate = nil;
        [player stop];
        // 手动停止不会回调 audioPlayerDidFinishPlaying，这里同步释放音频会话，避免后台占用影响下次录音/播放切换。
        [[AVAudioSession sharedInstance] setActive:NO error:NULL];
    }
    [self refreshVoiceStatesInVisibleCells];
}

- (NSString *)voiceCachePathForURLString:(NSString *)absoluteURL {
    if (absoluteURL.length == 0) {
        return nil;
    }
    NSArray *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *cache = caches.count > 0 ? [caches objectAtIndex:0] : NSTemporaryDirectory();
    NSString *dir = [cache stringByAppendingPathComponent:@"ZChatVoiceCache"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [dir stringByAppendingPathComponent:[ZCStableHashHex(absoluteURL) stringByAppendingString:@".audio"]];
}

- (void)cacheVoiceData:(NSData *)data forAbsoluteURL:(NSString *)absoluteURL {
    if (data.length == 0 || data.length > 2 * 1024 * 1024) {
        return;
    }
    NSString *path = [self voiceCachePathForURLString:absoluteURL];
    if (path.length > 0) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            @autoreleasepool {
                [data writeToFile:path atomically:YES];
            }
        });
    }
}

- (void)toggleVoicePlaybackForMessage:(ZCMessage *)message {
    NSDictionary *info = ZCParseVoiceContent(message.text);
    NSString *url = info[@"url"];
    if (url.length == 0) {
        [ZCHUD showToastWithText:@"语音消息不可用"];
        return;
    }
    NSString *messageID = message.messageID.length > 0 ? message.messageID : url;
    if (self.voicePlayingMessageID && [self.voicePlayingMessageID isEqualToString:messageID]) {
        [self stopVoicePlayback];
        return;
    }
    if (self.voiceLoadingMessageID && [self.voiceLoadingMessageID isEqualToString:messageID]) {
        return;
    }
    [self stopVoicePlayback];
    self.voiceSourceRawURL = url;
    self.voiceSourceMessageID = messageID;

    // 本地录音文件（自己刚发出的语音 / 离线演示）
    BOOL isRemote = [url hasPrefix:@"http://"] || [url hasPrefix:@"https://"] ||
                    [url hasPrefix:@"storage/"] || [url hasPrefix:@"/storage/"] || [url hasPrefix:@"data:"];
    if (!isRemote && [[NSFileManager defaultManager] fileExistsAtPath:url]) {
        NSData *localData = [NSData dataWithContentsOfFile:url];
        if (localData.length > 0) {
            [self playVoiceData:localData messageID:messageID];
            return;
        }
    }
    NSString *absolute = [ZCImageLoader absoluteImageURLStringForContent:url];
    if (absolute.length == 0) {
        [ZCHUD showToastWithText:@"语音消息不可用"];
        return;
    }
    // 已缓存过的语音直接从本地读，秒播且不重复消耗流量（断网也能重听）。
    NSString *cachePath = [self voiceCachePathForURLString:absolute];
    if (cachePath.length > 0 && [[NSFileManager defaultManager] fileExistsAtPath:cachePath]) {
        NSData *cachedData = [NSData dataWithContentsOfFile:cachePath];
        if (cachedData.length > 0) {
            [self playVoiceData:cachedData messageID:messageID];
            return;
        }
    }
    self.voiceLoadingMessageID = messageID;
    [self refreshVoiceStatesInVisibleCells];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    NSDictionary *headers = @{@"Accept": @"audio/*,*/*;q=0.8", @"Referer": @"https://zchat.appdoge.cn/"};
    [[ZCHTTPClient sharedClient] GET:absolute headers:headers completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        ZCChatViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        BOOL ok = !error && response.statusCode >= 200 && response.statusCode < 300 && data.length > 0;
        // 即便用户等待中途点了别处取消本次播放，下载成功的语音仍写入缓存供下次秒播。
        if (ok) {
            [strongSelf cacheVoiceData:data forAbsoluteURL:absolute];
        }
        if (![strongSelf.voiceLoadingMessageID isEqualToString:messageID]) return;
        strongSelf.voiceLoadingMessageID = nil;
        if (!ok) {
            [strongSelf refreshVoiceStatesInVisibleCells];
            [ZCHUD showToastWithText:@"语音加载失败，请检查网络"];
            return;
        }
        [strongSelf playVoiceData:data messageID:messageID];
    }];
}

- (void)playVoiceData:(NSData *)data messageID:(NSString *)messageID {
    if (data.length == 0) {
        [self refreshVoiceStatesInVisibleCells];
        return;
    }
    NSError *error = nil;
    AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:data error:&error];
    if (!player || error) {
        [self refreshVoiceStatesInVisibleCells];
        [ZCHUD showToastWithText:@"语音无法播放"];
        [self attemptVoiceTranscodeForMessageID:messageID];
        return;
    }
    if (![self setAudioSessionCategory:AVAudioSessionCategoryPlayback options:0]) {
        [self refreshVoiceStatesInVisibleCells];
        [ZCHUD showToastWithText:@"无法启用音频播放"];
        return;
    }
    player.delegate = self;
    [player prepareToPlay];
    if (![player play]) {
        [[AVAudioSession sharedInstance] setActive:NO error:NULL];
        [self refreshVoiceStatesInVisibleCells];
        [ZCHUD showToastWithText:@"语音无法播放"];
        [self attemptVoiceTranscodeForMessageID:messageID];
        return;
    }
    self.voicePlayer = player;
    self.voicePlayingMessageID = messageID;
    self.voiceLoadingMessageID = nil;
    [self refreshVoiceStatesInVisibleCells];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    if (player != self.voicePlayer) return;
    self.voicePlayer = nil;
    self.voicePlayingMessageID = nil;
    [[AVAudioSession sharedInstance] setActive:NO error:NULL];
    [self refreshVoiceStatesInVisibleCells];
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    if (player != self.voicePlayer) return;
    NSString *failedID = self.voicePlayingMessageID;
    [self stopVoicePlayback];
    [ZCHUD showToastWithText:@"语音播放失败"];
    [self attemptVoiceTranscodeForMessageID:failedID];
}

// 官方 voice_transcode 播放兜底：网页端 webm/ogg 录音在本机 AVAudioPlayer 解码失败时转码重试一次。
- (void)attemptVoiceTranscodeForMessageID:(NSString *)messageID {
    if (messageID.length == 0 || self.voiceTranscodeInFlight) return;
    if (![self.voiceSourceMessageID isEqualToString:messageID]) return;
    NSString *raw = self.voiceSourceRawURL;
    NSString *lower = [raw lowercaseString];
    if (!([lower hasSuffix:@".webm"] || [lower hasSuffix:@".ogg"])) return;
    if ([self.voiceTranscodeAttempted containsObject:messageID]) return;
    id<ZCChatService> service = [self service];
    if (!service || [service respondsToSelector:@selector(transcodeVoiceWithURL:completion:)] == NO) return;
    [self.voiceTranscodeAttempted addObject:messageID];
    self.voiceTranscodeInFlight = YES;
    [ZCHUD showToastWithText:@"正在转换语音格式…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service transcodeVoiceWithURL:raw completion:^(NSString *voiceURL, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ZCChatViewController *strongSelf = [weakSelf object];
            if (!strongSelf) return;
            strongSelf.voiceTranscodeInFlight = NO;
            if (error || voiceURL.length == 0) {
                [ZCHUD showToastWithText:@"语音格式转换失败"];
                return;
            }
            NSString *absolute = [ZCImageLoader absoluteImageURLStringForContent:voiceURL];
            if (absolute.length == 0) return;
            // 转码期间用户已切换播放其他语音时，放弃旧结果，避免抢占当前播放与加载状态
            if (![strongSelf.voiceSourceMessageID isEqualToString:messageID]) return;
            strongSelf.voiceSourceRawURL = voiceURL;
            strongSelf.voiceLoadingMessageID = messageID;
            [strongSelf refreshVoiceStatesInVisibleCells];
            NSDictionary *headers = @{@"Accept": @"audio/*,*/*;q=0.8", @"Referer": @"https://zchat.appdoge.cn/"};
            [[ZCHTTPClient sharedClient] GET:absolute headers:headers completion:^(NSData *data, NSHTTPURLResponse *response, NSError *getError) {
                ZCChatViewController *innerSelf = [weakSelf object];
                if (!innerSelf) return;
                BOOL ok = !getError && response.statusCode >= 200 && response.statusCode < 300 && data.length > 0;
                if (ok) [innerSelf cacheVoiceData:data forAbsoluteURL:absolute];
                if (![innerSelf.voiceLoadingMessageID isEqualToString:messageID] ||
                    ![innerSelf.voiceSourceMessageID isEqualToString:messageID]) return;
                innerSelf.voiceLoadingMessageID = nil;
                if (!ok) {
                    [innerSelf refreshVoiceStatesInVisibleCells];
                    [ZCHUD showToastWithText:@"转换后语音下载失败"];
                    return;
                }
                [innerSelf playVoiceData:data messageID:messageID];
            }];
        });
    }];
}

- (void)voiceHoldBegan {
    if ([self offlineSendBlocked]) return;
    self.voiceTouchActive = YES;
    if (self.voiceRecorder) return;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    if ([session respondsToSelector:@selector(requestRecordPermission:)]) {
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        [session requestRecordPermission:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                ZCChatViewController *strongSelf = [weakSelf object];
                if (!strongSelf || !strongSelf.voiceTouchActive) return;
                if (!granted) {
                    strongSelf.voiceTouchActive = NO;
                    ZCShowAlert(@"无法使用麦克风", @"请在系统设置中允许 ZChat 使用麦克风");
                    return;
                }
                [strongSelf startVoiceRecordingNow];
            });
        }];
    } else {
        [self startVoiceRecordingNow];
    }
}

- (void)voiceHoldEnded {
    self.voiceTouchActive = NO;
    if (self.voiceRecorder) [self finishVoiceRecordingAndSend:YES];
}

- (void)voiceHoldCancelled {
    self.voiceTouchActive = NO;
    if (self.voiceRecorder && !self.voiceStopInProgress) [self discardVoiceRecording];
}

- (void)voiceTimerFired:(NSTimer *)timer {
    if (!self.voiceRecorder || !self.voiceStartedAt) return;
    NSTimeInterval elapsed = MAX(0.0, -[self.voiceStartedAt timeIntervalSinceNow]);
    self.voiceStatusLabel.text = [NSString stringWithFormat:@"%.1f / 15 秒", MIN(15.0, elapsed)];
    if (elapsed >= 15.0) {
        self.voiceTouchActive = NO;
        [self finishVoiceRecordingAndSend:YES];
        [ZCHUD showToastWithText:@"已到 15 秒，自动发送"];
    }
}

- (void)discardVoiceRecording {
    self.voiceTouchActive = NO;
    self.voiceStopInProgress = NO;
    self.voicePendingSend = NO;
    self.voicePendingElapsed = 0.0;
    [self.voiceTimer invalidate];
    self.voiceTimer = nil;
    AVAudioRecorder *recorder = self.voiceRecorder;
    NSString *recordingPath = self.voiceRecordingPath;
    self.voiceRecorder = nil;
    self.voiceRecordingPath = nil;
    self.voiceStartedAt = nil;
    if (recorder) {
        recorder.delegate = nil;
        [recorder stop];
        if (recordingPath.length > 0) [[NSFileManager defaultManager] removeItemAtPath:recordingPath error:NULL];
    }
    [[AVAudioSession sharedInstance] setActive:NO error:NULL];
    self.voiceHoldButton.enabled = YES;
    [self.voiceHoldButton setTitle:@"按住 说话" forState:UIControlStateNormal];
    self.voiceStatusLabel.text = @"按住说话，松开发送，最长 15 秒";
}

- (void)finishVoiceRecordingAndSend:(BOOL)shouldSend {
    AVAudioRecorder *recorder = self.voiceRecorder;
    if (!recorder || self.voiceStopInProgress) return;
    NSTimeInterval elapsed = MAX(0.0, -[self.voiceStartedAt timeIntervalSinceNow]);
    [self.voiceTimer invalidate];
    self.voiceTimer = nil;
    self.voiceTouchActive = NO;
    // 不在这里直接读文件：先等 AVAudioRecorder 停止并把 m4a 收尾，
    // 由 audioRecorderDidFinishRecording:successfully: 统一继续。
    self.voiceStopInProgress = YES;
    self.voicePendingSend = shouldSend;
    self.voicePendingElapsed = elapsed;
    [self.voiceHoldButton setTitle:@"按住 说话" forState:UIControlStateNormal];
    [recorder stop];
}

- (void)sendRecordedVoiceAtPath:(NSString *)localPath duration:(NSInteger)duration {
    if (localPath.length == 0) return;
    id<ZCChatService> service = [self service];
    if (!service) {
        self.voiceHoldButton.enabled = YES;
        self.voiceStatusLabel.text = @"当前未连接，暂时无法发送";
        [[NSFileManager defaultManager] removeItemAtPath:localPath error:NULL];
        return;
    }
    // 发送前校验文件可解析且时长 > 0，避免把损坏/空白的 m4a 发出去（对端听不到声音）
    NSError *probeError = nil;
    AVAudioPlayer *probe = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:localPath] error:&probeError];
    if (!probe || probeError || probe.duration <= 0.05) {
        [[NSFileManager defaultManager] removeItemAtPath:localPath error:NULL];
        self.voiceStatusLabel.text = @"录音文件无效，请重试";
        ZCShowAlert(@"录音失败", @"录音文件无效，请重新按住说话");
        return;
    }
    self.voiceHoldButton.enabled = NO;
    self.voiceStatusLabel.text = @"正在准备语音…";
    NSInteger finalDuration = MAX(1, MIN(15, duration));
    NSString *peerID = self.peerID;
    [ZCHUD showWithText:@"正在发送语音…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSData *audioData = [NSData dataWithContentsOfFile:localPath];
            dispatch_async(dispatch_get_main_queue(), ^{
                ZCChatViewController *strongSelf = [weakSelf object];
                if (!strongSelf) return;
                strongSelf.voiceHoldButton.enabled = YES;
                if (audioData.length == 0) {
                    [ZCHUD hide];
                    strongSelf.voiceStatusLabel.text = @"语音读取失败，请重试";
                    return;
                }
                [strongSelf setAttachmentPanelVisible:NO emojiVisible:NO animated:NO];
                [service sendVoiceData:audioData localPath:localPath duration:finalDuration toPeer:peerID completion:^(ZCMessage *message, NSError *error) {
                    [ZCHUD hide];
                    if (error) {
                        if ([[ZCChatClient sharedClient].mode isEqualToString:ZCModeOnline] && !service.sessionOnline) {
                            [ZCHUD showToastWithText:@"网络未连接，语音未能发送"];
                        } else {
                            ZCShowAlert(@"语音发送失败", error.localizedDescription ?: @"语音未能发送");
                        }
                    } else if (message.text.length > 0) {
                        // 上传成功后消息里的 url 已换成服务器地址，把本地录音按该 URL 写入缓存，自己回听无需重新联网下载。
                        NSString *remoteURL = [ZCParseVoiceContent(message.text) objectForKey:@"url"];
                        NSString *abs = [ZCImageLoader absoluteImageURLStringForContent:remoteURL];
                        if (abs.length > 0) {
                            [strongSelf cacheVoiceData:audioData forAbsoluteURL:abs];
                        }
                    }
                }];
            });
        }
    });
}

- (void)audioRecorderBeginInterruption:(AVAudioRecorder *)recorder {
    if (self.voiceStopInProgress) return;
    if (recorder == self.voiceRecorder) [self discardVoiceRecording];
}

- (void)audioRecorderDidFinishRecording:(AVAudioRecorder *)recorder successfully:(BOOL)flag {
    if (recorder != self.voiceRecorder) return;
    if (!self.voiceStopInProgress) {
        if (!flag) {
            [self discardVoiceRecording];
            ZCShowAlert(@"录音失败", @"录音被系统中断，请重试");
        }
        return;
    }
    NSString *localPath = self.voiceRecordingPath;
    NSTimeInterval elapsed = self.voicePendingElapsed;
    BOOL shouldSend = self.voicePendingSend;
    self.voiceStopInProgress = NO;
    self.voicePendingSend = NO;
    self.voicePendingElapsed = 0.0;
    self.voiceRecorder = nil;
    self.voiceRecordingPath = nil;
    self.voiceStartedAt = nil;
    self.voiceTouchActive = NO;
    [[AVAudioSession sharedInstance] setActive:NO error:NULL];
    if (!flag) {
        if (localPath.length > 0) [[NSFileManager defaultManager] removeItemAtPath:localPath error:NULL];
        self.voiceStatusLabel.text = @"录音失败，请重试";
        ZCShowAlert(@"录音失败", @"录音未能完成，请重试");
        return;
    }
    if (!shouldSend || elapsed < 0.4) {
        if (localPath.length > 0) [[NSFileManager defaultManager] removeItemAtPath:localPath error:NULL];
        self.voiceStatusLabel.text = elapsed < 0.4 ? @"录音太短，请重新按住说话" : @"已取消录音";
        return;
    }
    NSInteger duration = MAX(1, MIN(15, (NSInteger)ceil(elapsed)));
    [self sendRecordedVoiceAtPath:localPath duration:duration];
}

- (BOOL)textViewShouldBeginEditing:(UITextView *)textView {
    if (self.attachmentPanelVisible) {
        [self setAttachmentPanelVisible:NO emojiVisible:NO animated:YES];
    }
    return YES;
}

- (void)emojiChoiceTapped:(UIButton *)button {
    if (button.tag < 0 || (NSUInteger)button.tag >= self.emojiChoices.count) return;
    NSString *emoji = self.emojiChoices[(NSUInteger)button.tag];
    NSMutableString *text = [self.textView.text mutableCopy];
    NSRange range = self.textView.selectedRange;
    if (range.location == NSNotFound || NSMaxRange(range) > text.length) {
        range = NSMakeRange(text.length, 0);
    }
    [text replaceCharactersInRange:range withString:emoji];
    self.textView.text = text;
    self.textView.selectedRange = NSMakeRange(range.location + emoji.length, 0);
    // Programmatic UITextView edits do not emit textViewDidChange on old iOS.
    [self textViewDidChange:self.textView];
}

- (void)applyTheme {
    self.view.backgroundColor = ZCLightBackgroundColor();
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    self.bannerView.backgroundColor = ZCBannerBackgroundColor();
    self.bannerLabel.textColor = ZCBannerTextColor();
    self.inputTopLine.backgroundColor = ZCSeparatorColor();
    self.memberPanel.backgroundColor = ZCSurfaceColor();
    self.memberTableView.separatorColor = ZCSeparatorColor();
    self.memberSearchField.textColor = ZCTextColor();
    self.textView.textColor = ZCTextColor();
    self.inputPlaceholderLabel.textColor = ZCMutedTextColor();
    [self.historyHeader applyTheme];

    self.attachmentPanel.backgroundColor = ZCInputBarColor();
    self.attachmentPanelBackgroundView.hidden = YES;
    self.attachmentTopLine.backgroundColor = ZCSeparatorColor();
    self.emojiPanel.backgroundColor = [UIColor clearColor];
    self.voicePanel.backgroundColor = [UIColor clearColor];
    self.voiceStatusLabel.textColor = ZCMutedTextColor();
    self.voiceHoldButton.backgroundColor = ZCPrimaryBlueColor();

    if (ZCIsFlatStyle()) {
        self.inputBar.backgroundColor = ZCInputBarColor();
        self.inputTopLine.hidden = NO;
        self.inputBarBackgroundView.hidden = YES;
        self.textFieldBackgroundView.hidden = YES;
        self.textView.backgroundColor = ZCSurfaceColor();
        self.textView.layer.cornerRadius = 6.0;
        self.textView.layer.borderWidth = 0.5;
        self.textView.layer.borderColor = ZCSeparatorColor().CGColor;
        self.textView.layer.masksToBounds = YES;
        self.plusButton.backgroundColor = ZCSurfaceColor();
        [self.plusButton setBackgroundImage:nil forState:UIControlStateNormal];
        [self.plusButton setBackgroundImage:nil forState:UIControlStateHighlighted];
        self.plusButton.layer.cornerRadius = 6.0;
        self.plusButton.layer.borderWidth = 0.5;
        self.plusButton.layer.borderColor = ZCSeparatorColor().CGColor;
        self.plusButton.adjustsImageWhenHighlighted = YES;
        [self.sendButton setBackgroundImage:nil forState:UIControlStateNormal];
        [self.sendButton setBackgroundImage:nil forState:UIControlStateHighlighted];
        self.sendButton.backgroundColor = ZCPrimaryBlueColor();
        self.sendButton.layer.borderWidth = 0.0;
        self.sendButton.titleLabel.shadowColor = nil;
        [self.voiceHoldButton setBackgroundImage:nil forState:UIControlStateNormal];
    } else {
        // iOS 5/6：输入栏整体拟物化，深色模式换一组暗色参数
        BOOL dark = ZCIsDarkModeEnabled();

        // 底条：仅细金属渐变 + 边线，不叠加半透明高光遮罩
        self.inputBar.backgroundColor = [UIColor clearColor];
        // 底图已包含顶边，隐藏独立遮罩，避免两条线叠成双层灰边。
        self.inputTopLine.hidden = YES;
        self.inputBarBackgroundView.hidden = NO;
        self.inputBarBackgroundView.image = ZCInputBarBackgroundImage();

        // 功能面板：沿用同款金属渐变底图，与输入栏构成 iOS 6 风格的整体工具条
        self.attachmentPanel.backgroundColor = [UIColor clearColor];
        self.attachmentPanelBackgroundView.hidden = NO;
        self.attachmentPanelBackgroundView.image = ZCInputBarBackgroundImage();

        // 输入框：凹槽样式（描边 + 轻微顶部内阴影）
        self.textFieldBackgroundView.hidden = NO;
        self.textFieldBackgroundView.image = ZCInsetFieldBackgroundImageForCapsule(self.textFieldCapsule);
        self.textView.backgroundColor = [UIColor clearColor];
        self.textView.layer.borderWidth = 0.0;

        // 加号：32pt 圆形金属按钮；透明圆角图避免为裁剪渐变而牺牲外发光。
        unsigned int plusBase = dark ? 0x4A4A4F : 0xEDF0F5;
        CGSize plusSize = CGSizeMake(32.0, 32.0);
        UIImage *plusBg = ZCChatRoundedGradientImage(ZCShadedHex(plusBase, 20),
                                                     ZCShadedHex(plusBase, -20),
                                                     plusSize, 16.0);
        UIImage *plusPressedBg = ZCChatRoundedGradientImage(ZCShadedHex(plusBase, -8),
                                                            ZCShadedHex(plusBase, -38),
                                                            plusSize, 16.0);
        self.plusButton.backgroundColor = [UIColor clearColor];
        [self.plusButton setBackgroundImage:plusBg forState:UIControlStateNormal];
        [self.plusButton setBackgroundImage:plusPressedBg forState:UIControlStateHighlighted];
        self.plusButton.layer.cornerRadius = 16.0;
        self.plusButton.layer.borderWidth = 0.5;
        self.plusButton.layer.borderColor = ZCColorFromHex(ZCShadedHex(plusBase, -55)).CGColor;
        self.plusButton.adjustsImageWhenHighlighted = NO;

        // 发送按钮：经典 16pt 胶囊渐变 + 文字刻痕阴影。
        unsigned int sendBase = dark ? 0x4A9BFF : 0x2E7CF6;
        UIImage *sendBg = ZCChatRoundedGradientImage(ZCShadedHex(sendBase, 36),
                                                     ZCShadedHex(sendBase, -24),
                                                     CGSizeMake(58.0, 32.0), 16.0);
        self.sendButton.backgroundColor = [UIColor clearColor];
        [self.sendButton setBackgroundImage:sendBg forState:UIControlStateNormal];
        self.sendButton.layer.cornerRadius = 16.0;
        self.sendButton.layer.borderWidth = 0.5;
        self.sendButton.layer.borderColor = ZCColorFromHex(ZCShadedHex(sendBase, -48)).CGColor;
        self.sendButton.layer.masksToBounds = NO;
        self.sendButton.titleLabel.shadowColor = [UIColor colorWithWhite:0.0 alpha:0.35];
        self.sendButton.titleLabel.shadowOffset = CGSizeMake(0.0, -1.0);
        self.voiceHoldButton.backgroundColor = [UIColor clearColor];
        [self.voiceHoldButton setBackgroundImage:ZCChatRoundedGradientImage(ZCShadedHex(sendBase, 36),
                                                                            ZCShadedHex(sendBase, -24),
                                                                            CGSizeMake(200.0, 40.0), 7.0)
                                        forState:UIControlStateNormal];
    }
    [self updateAttachmentPanelAppearance];
    [self.tableView reloadData];
}

- (void)themeDidChange:(NSNotification *)notification {
    void (^apply)(void) = ^{
        [self applyTheme];
        [self updateConnectionBanner];
    };
    if ([NSThread isMainThread]) {
        apply();
    } else {
        dispatch_async(dispatch_get_main_queue(), apply);
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_voiceTimer invalidate];
    _voicePlayer.delegate = nil;
    [_voicePlayer stop];
    _voiceRecorder.delegate = nil;
    [_voiceRecorder stop];
}

- (id<ZCChatService>)service {
    return [ZCChatClient sharedClient].service;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    ZCApplyNavigationBarAppearance(self.navigationController.navigationBar);
    [self layoutContent];
    for (ZCContact *contact in [self service].contacts) {
        if ([contact.userID isEqualToString:self.peerID] && contact.displayName.length > 0) {
            self.title = contact.displayName;
            break;
        }
    }
    [[self service] setActivePeerID:self.peerID];
    [self reloadMessagesFromStore];
    [self updateConnectionBanner];
    if (self.messages.count > 0) {
        [self scrollToBottomAnimated:NO];
    }
}

- (void)infoTapped {
    if (ZCIsGroupChatKey(self.peerID)) {
        ZCGroupInfoViewController *info = [[ZCGroupInfoViewController alloc] initWithGroupKey:self.peerID groupName:self.peerName];
        [self.navigationController pushViewController:info animated:YES];
    } else {
        ZCFriendInfoViewController *info = [[ZCFriendInfoViewController alloc] initWithUserID:self.peerID
                                                                                        name:self.peerName
                                                                                      avatar:nil
                                                                                    isFriend:YES];
        [self.navigationController pushViewController:info animated:YES];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self layoutContent];
    if (!self.initialLoadStarted) {
        ZCEventTrace(@"chat_initial_fetch_begin");
        self.initialLoadStarted = YES;
        [self fetchMessagesWithUserAction:NO initial:YES];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self saveDraftText:self.textView.text];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self stopVoicePlayback];
    if (self.voiceRecorder && !self.voiceStopInProgress) [self discardVoiceRecording];
    self.voiceTouchActive = NO;
    [self.view endEditing:YES];
    [[self service] setActivePeerID:nil];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutContent];
}

- (void)layoutContent {
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    if (width <= 0 || height <= 0) {
        return;
    }

    BOOL wasNearBottom = [self isNearBottom];
    CGFloat inputBarTopBeforeLayout = CGRectGetMinY(self.inputBar.frame);

    // The compact bar is 40pt at rest. A capsule gets extra horizontal
    // breathing room; as soon as text wraps, both shape and inset change.
    CGFloat fieldX = 46.0;
    CGFloat outerPaddingY = 0.0;
    CGFloat textInsetTop = 4.0;
    CGFloat lineFragmentPadding = 5.0;
    CGFloat fieldWidth = MAX(80.0, width - fieldX - 8.0 - 58.0 - 6.0);
    UIFont *inputFont = self.textView.font ?: [UIFont systemFontOfSize:15.0];
    CGFloat lineHeight = ceil(inputFont.lineHeight);
    if (lineHeight <= 0.0) lineHeight = 18.0;
    CGFloat minTextHeight = MAX(26.0, lineHeight + textInsetTop * 2.0);
    CGFloat maxTextHeight = 76.0;

    self.textView.contentInset = UIEdgeInsetsZero;
    if ([self.textView respondsToSelector:@selector(setTextContainerInset:)]) {
        self.textView.textContainerInset = UIEdgeInsetsMake(textInsetTop, 0.0, textInsetTop, 0.0);
    }
    self.textView.scrollEnabled = NO;
    self.textView.showsVerticalScrollIndicator = NO;

    CGFloat outerPaddingX = self.textFieldCapsule ? 6.0 : 2.0;
    CGFloat textWidth = MAX(60.0, fieldWidth - outerPaddingX * 2.0);
    self.textView.frame = CGRectMake(0.0, 0.0, textWidth, minTextHeight);
    CGSize fittingSize = [self.textView sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)];
    CGFloat rawTextHeight = MAX(minTextHeight, ceil(fittingSize.height));
    BOOL capsule = rawTextHeight <= minTextHeight + 1.0;
    if (capsule != self.textFieldCapsule) {
        self.textFieldCapsule = capsule;
        if (!ZCIsFlatStyle()) {
            self.textFieldBackgroundView.image = ZCInsetFieldBackgroundImageForCapsule(capsule);
        }
        outerPaddingX = capsule ? 6.0 : 2.0;
        textWidth = MAX(60.0, fieldWidth - outerPaddingX * 2.0);
        self.textView.frame = CGRectMake(0.0, 0.0, textWidth, minTextHeight);
        fittingSize = [self.textView sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)];
        rawTextHeight = MAX(minTextHeight, ceil(fittingSize.height));
    }
    CGFloat textHeight = MIN(maxTextHeight, rawTextHeight);
    BOOL needsScroll = rawTextHeight > maxTextHeight;
    self.textView.scrollEnabled = needsScroll;
    self.textView.showsVerticalScrollIndicator = needsScroll;
    if (!needsScroll) self.textView.contentOffset = CGPointZero;

    CGFloat fieldHeight = textHeight + outerPaddingY * 2.0;
    CGFloat baseInputBarHeight = MAX(40.0, fieldHeight + 8.0);
    CGFloat attachmentHeight = self.attachmentPanelVisible
        ? (self.emojiPanelVisible ? kZCAttachmentEmojiPanelHeight
           : (self.voicePanelVisible ? kZCAttachmentVoicePanelHeight : kZCAttachmentFunctionPanelHeight)) : 0.0;
    CGFloat inputBarHeight = baseInputBarHeight + attachmentHeight;
    CGFloat availableHeight = MAX(inputBarHeight, height - self.keyboardHeight);
    CGFloat inputBarTop = availableHeight - inputBarHeight;
    CGFloat fieldY = (baseInputBarHeight - fieldHeight) / 2.0;

    self.inputBar.frame = CGRectMake(0.0, inputBarTop, width, inputBarHeight);
    self.inputTopLine.frame = CGRectMake(0.0, 0.0, width, 0.5);
    self.inputBarBackgroundView.frame = self.inputBar.bounds;
    CGFloat controlHeight = 32.0;
    CGFloat controlY = (baseInputBarHeight - controlHeight) / 2.0;
    self.plusButton.frame = CGRectMake(8.0, controlY, 32.0, controlHeight);
    self.textFieldBackgroundView.frame = CGRectMake(fieldX, fieldY, fieldWidth, fieldHeight);
    CGRect textFrame = CGRectMake(fieldX + outerPaddingX,
                                  fieldY + outerPaddingY,
                                  textWidth,
                                  textHeight);
    self.textView.frame = textFrame;
    // 用插入点位置校准 placeholder，兼容不同 iOS 版本 UITextView 默认的左右内边距差异
    CGFloat placeholderX = textFrame.origin.x + lineFragmentPadding;
    CGFloat placeholderY = textFrame.origin.y + textInsetTop;
    UITextPosition *startPosition = self.textView.beginningOfDocument;
    if (startPosition) {
        CGRect caretRect = [self.textView caretRectForPosition:startPosition];
        if (caretRect.size.height > 0.0 && caretRect.size.height < 80.0 && caretRect.origin.x >= 0.0) {
            placeholderX = textFrame.origin.x + caretRect.origin.x;
            placeholderY = textFrame.origin.y + caretRect.origin.y;
        }
    }
    self.inputPlaceholderLabel.frame = CGRectMake(placeholderX,
                                                  placeholderY,
                                                  textWidth - (placeholderX - textFrame.origin.x),
                                                  lineHeight);
    self.sendButton.frame = CGRectMake(width - 66.0, controlY, 58.0, controlHeight);

    self.attachmentPanel.frame = CGRectMake(0.0, baseInputBarHeight, width, attachmentHeight);
    self.attachmentPanelBackgroundView.frame = self.attachmentPanel.bounds;
    self.attachmentTopLine.frame = CGRectMake(0.0, 0.0, width, 0.5);
    // 功能按钮改为纯图标 + 居中方形（iOS 6 拟物按钮），触控区 48pt
    CGFloat featureWidth = width / 4.0;
    CGFloat featureSide = 48.0;
    CGFloat featureY = MAX(0.0, floor((kZCAttachmentFunctionPanelHeight - featureSide) / 2.0));
    CGFloat featureInset = MAX(0.0, floor((featureWidth - featureSide) / 2.0));
    self.emojiButton.frame = CGRectMake(featureInset, featureY, featureSide, featureSide);
    self.imageButton.frame = CGRectMake(featureWidth + featureInset, featureY, featureSide, featureSide);
    self.voiceButton.frame = CGRectMake(featureWidth * 2.0 + featureInset, featureY, featureSide, featureSide);
    self.appDogeButton.frame = CGRectMake(featureWidth * 3.0 + featureInset, featureY, featureSide, featureSide);
    self.emojiPanel.frame = CGRectMake(0.0, kZCAttachmentFunctionPanelHeight,
                                       width, MAX(0.0, attachmentHeight - kZCAttachmentFunctionPanelHeight));
    self.voicePanel.frame = self.emojiPanel.frame;
    self.voiceStatusLabel.frame = CGRectMake(10.0, 10.0, width - 20.0, 20.0);
    self.voiceHoldButton.frame = CGRectMake(MAX(12.0, (width - 200.0) / 2.0), 34.0,
                                            MIN(200.0, width - 24.0), 40.0);
    CGFloat emojiWidth = width / 8.0;
    for (UIView *subview in self.emojiPanel.subviews) {
        if (![subview isKindOfClass:[UIButton class]]) continue;
        NSInteger index = subview.tag;
        NSInteger row = index / 8;
        NSInteger column = index % 8;
        subview.frame = CGRectMake(column * emojiWidth, 7.0 + row * 48.0, emojiWidth, 46.0);
    }

    self.bannerView.frame = CGRectMake(0.0, 0.0, width, 22.0);
    self.bannerLabel.frame = CGRectMake(8.0, 3.0, width - 16.0, 16.0);
    BOOL showBanner = !self.bannerView.hidden;
    self.tableView.frame = CGRectMake(0.0, 0.0, width, inputBarTop);
    UIEdgeInsets insets = UIEdgeInsetsMake(showBanner ? 22.0 : 0.0, 0.0, 0.0, 0.0);
    self.tableView.contentInset = insets;
    self.tableView.scrollIndicatorInsets = insets;
    self.loadingView.center = CGPointMake(width / 2.0, inputBarTop / 2.0);

    // @ 面板始终完整落在输入栏上方；空间不足时压缩列表，绝不使用负 y。
    CGFloat panelTopLimit = showBanner ? 22.0 : 0.0;
    CGFloat panelHeight = MIN(240.0, MAX(0.0, inputBarTop - panelTopLimit));
    self.memberPanel.frame = CGRectMake(0.0, inputBarTop - panelHeight, width, panelHeight);
    self.memberPanel.hidden = !self.memberPanelVisible || panelHeight < 88.0;
    self.memberSearchField.frame = CGRectMake(10.0, 8.0, width - 78.0, 30.0);
    self.memberTableView.frame = CGRectMake(0.0, 44.0, width, MAX(0.0, panelHeight - 44.0));

    // 输入栏变高时，如果用户本来就在底部，让最后一条消息跟随可见区域上移。
    if (wasNearBottom && self.messages.count > 0 &&
        fabs(inputBarTop - inputBarTopBeforeLayout) > 0.5) {
        [self scrollToBottomAnimated:NO];
    }
}

- (BOOL)canAnimateAppendFromMessages:(NSArray *)oldMessages toMessages:(NSArray *)newMessages {
    if (oldMessages.count == 0 || newMessages.count <= oldMessages.count) {
        return NO;
    }
    if (!self.view.window) {
        return NO;
    }
    if ((NSUInteger)[self.tableView numberOfRowsInSection:0] != oldMessages.count) {
        return NO;
    }
    // 只有“在尾部追加了若干条新消息”才走插入动画；顺序或内容变化时退回整表刷新
    NSUInteger oldCount = oldMessages.count;
    for (NSUInteger i = 0; i < oldCount; i++) {
        if (oldMessages[i] != newMessages[i]) {
            return NO;
        }
    }
    return YES;
}

- (void)reloadMessagesFromStore {
    NSArray *messages = [[self service] messagesForPeer:self.peerID] ?: @[];
    if (!ZCIsGroupChatKey(self.peerID)) {
        NSString *peerAvatar = nil;
        for (ZCContact *contact in [[self service] contacts]) {
            if ([contact.userID isEqualToString:self.peerID]) {
                peerAvatar = contact.avatarPath;
                break;
            }
        }
        self.peerAvatarPath = peerAvatar;
    } else {
        self.peerAvatarPath = nil;
    }
    NSArray *oldMessages = self.messages ?: @[];
    BOOL appendAnimated = [self canAnimateAppendFromMessages:oldMessages toMessages:messages];
    self.messages = messages;
    if (appendAnimated) {
        // 新消息只在尾部插入对应行（带淡入动画），避免整表 reloadData 的闪烁与卡顿
        NSMutableArray *indexPaths = [NSMutableArray arrayWithCapacity:messages.count - oldMessages.count];
        for (NSUInteger i = oldMessages.count; i < messages.count; i++) {
            [indexPaths addObject:[NSIndexPath indexPathForRow:(NSInteger)i inSection:0]];
        }
        [self.tableView beginUpdates];
        // 高频消息到达时不用行淡入，减少每行 alpha 动画叠加造成的掉帧。
        [self.tableView insertRowsAtIndexPaths:indexPaths withRowAnimation:UITableViewRowAnimationNone];
        [self.tableView endUpdates];
    } else {
        [self.tableView reloadData];
    }
}

- (void)updateSendButtonState {
    id<ZCChatService> service = [self service];
    NSString *mode = [ZCChatClient sharedClient].mode;
    BOOL sessionReady = ([mode isEqualToString:ZCModeOnline] && service) ? service.sessionOnline : YES;
    NSString *trimmed = [self.textView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL enabled = trimmed.length > 0 && sessionReady;
    self.sendButton.enabled = enabled;
    // 直接设置 alpha，避免每次联网状态变化都为按钮启动一个补间动画。
    self.sendButton.alpha = enabled ? 1.0 : 0.45;
}

- (BOOL)offlineSendBlocked {
    id<ZCChatService> service = [self service];
    NSString *mode = [ZCChatClient sharedClient].mode;
    if ([mode isEqualToString:ZCModeOnline] && service && !service.sessionOnline) {
        [ZCHUD showToastWithText:@"当前处于离线缓存模式，联网后再发送"];
        return YES;
    }
    return NO;
}

- (void)updateConnectionBanner {
    id<ZCChatService> service = [self service];
    NSString *mode = [ZCChatClient sharedClient].mode;
    BOOL show = NO;
    NSString *bannerText = @"连接已断开，正在重连…（可点右上角刷新）";
    BOOL groupBanned = NO;
    for (ZCContact *contact in service.contacts) {
        if ([contact.userID isEqualToString:self.peerID] && contact.banned) groupBanned = YES;
    }
    if (groupBanned) {
        show = YES;
        bannerText = @"该群聊已被封禁，无法发送消息";
    } else if (service.accountMuted) {
        show = YES;
        bannerText = service.muteUntilText.length > 0
            ? [NSString stringWithFormat:@"账号已被禁言 · 解除时间：%@", service.muteUntilText]
            : @"账号已被禁言，暂时无法发送消息";
    } else if (service && [mode isEqualToString:ZCModeOnline] && !service.sessionOnline) {
        show = YES;
        bannerText = @"离线缓存 · 联网后自动同步，草稿已保留";
    } else if (service && [mode isEqualToString:ZCModeOnline] && !service.connected) {
        show = YES;
    }
    self.bannerLabel.text = bannerText;
    BOOL wasHidden = self.bannerView.hidden;
    self.bannerView.hidden = !show;
    if (show && wasHidden) {
        self.bannerView.alpha = 0.0;
        [UIView animateWithDuration:0.2
                              delay:0.0
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
                             self.bannerView.alpha = 1.0;
                         }
                         completion:nil];
    } else if (show) {
        self.bannerView.alpha = 1.0;
    }
    [self layoutContent];
}

- (BOOL)isNearBottom {
    CGFloat contentHeight = self.tableView.contentSize.height;
    CGFloat visibleHeight = self.tableView.bounds.size.height;
    if (contentHeight <= visibleHeight + 1.0) {
        return YES;
    }
    CGFloat bottom = self.tableView.contentOffset.y + visibleHeight;
    return bottom >= contentHeight - 70.0;
}

- (void)scrollToBottomAnimated:(BOOL)animated {
    if (self.messages.count == 0) {
        return;
    }
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_async(dispatch_get_main_queue(), ^{
        ZCChatViewController *strongSelf = [weakSelf object];
        if (!strongSelf || strongSelf.messages.count == 0) {
            return;
        }
        if (strongSelf.tableView.bounds.size.width <= 1.0 || strongSelf.tableView.bounds.size.height <= 1.0) return;
        [strongSelf.tableView layoutIfNeeded];
        NSInteger lastRow = (NSInteger)strongSelf.messages.count - 1;
        NSInteger tableRows = [strongSelf.tableView numberOfRowsInSection:0];
        if (lastRow >= tableRows || tableRows <= 0) return;
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:lastRow inSection:0];
        [strongSelf.tableView scrollToRowAtIndexPath:indexPath
                                     atScrollPosition:UITableViewScrollPositionBottom
                                             animated:animated];
    });
}

- (void)fetchMessagesWithUserAction:(BOOL)userAction initial:(BOOL)initial {
    id<ZCChatService> service = [self service];
    if (!service) {
        return;
    }
    if ([[ZCChatClient sharedClient].mode isEqualToString:ZCModeOnline] && !service.sessionOnline) {
        // 会话尚未 online：只展示本地缓存，不发起无效请求、不弹模态错误；上线后自动补同步。
        self.needsSessionOnlineSync = YES;
        self.refreshing = NO;
        self.refreshingByUser = NO;
        self.refreshButton.enabled = YES;
        self.refreshButton.title = @"刷新";
        [self.loadingView stopAnimating];
        if (initial) self.initialLoadFinished = YES;
        if (userAction) [ZCHUD showToastWithText:@"离线模式，联网后会自动同步"];
        [self updateSendButtonState];
        return;
    }
    if (self.refreshing) {
        return;
    }
    self.refreshing = YES;
    self.refreshingByUser = userAction;
    self.refreshButton.enabled = NO;
    self.refreshButton.title = @"刷新中";
    [self updateSendButtonState];
    if (initial && self.messages.count == 0) {
        [self.loadingView startAnimating];
    }
    [service fetchMessagesWithPeer:self.peerID beforeID:nil markRead:YES completion:^(NSArray *messages, NSError *error) {
      void (^handleResult)(void) = ^{
        ZCEventTrace(error ? @"chat_initial_fetch_error" : @"chat_initial_fetch_ok");
        self.refreshing = NO;
        self.refreshingByUser = NO;
        self.refreshButton.enabled = YES;
        self.refreshButton.title = @"刷新";
        [self.loadingView stopAnimating];
        [self updateSendButtonState];
        if (error) {
            if (!service.sessionOnline && [[ZCChatClient sharedClient].mode isEqualToString:ZCModeOnline]) {
                self.needsSessionOnlineSync = YES;
                if (initial) self.initialLoadFinished = YES;
                [self updateConnectionBanner];
                if (userAction) [ZCHUD showToastWithText:@"网络不可用，联网后会自动同步"];
                return;
            }
            if (userAction || (initial && self.messages.count == 0)) {
                ZCShowAlert(@"加载失败", error.localizedDescription ?: @"无法获取消息");
                if (initial) {
                    self.initialLoadFinished = YES;
                }
            }
            return;
        }
        self.needsSessionOnlineSync = NO;
        [self scheduleMessageReloadAndScroll];
        if (initial) {
            self.initialLoadFinished = YES;
        }
      };
      if ([NSThread isMainThread]) handleResult(); else dispatch_async(dispatch_get_main_queue(), handleResult);
    }];
}

- (void)loadOlderMessages {
    if ([self offlineSendBlocked]) {
        [self.historyHeader endRefreshing];
        return;
    }
    if (self.loadingHistory) return;
    if (!self.hasMoreHistory || self.messages.count == 0) {
        [self.historyHeader endRefreshing];
        [ZCHUD showToastWithText:@"没有更早的消息了"];
        return;
    }
    // firstObject 是 iOS 7+ API，iOS 4~6 裸调会 unrecognized selector。
    ZCMessage *oldest = self.messages.count > 0 ? [self.messages objectAtIndex:0] : nil;
    if (oldest.messageID.length == 0) {
        [self.historyHeader endRefreshing];
        return;
    }
    self.loadingHistory = YES;
    CGFloat oldContentHeight = self.tableView.contentSize.height;
    CGPoint oldOffset = self.tableView.contentOffset;
    NSString *oldOldestID = oldest.messageID;
    [[self service] fetchMessagesWithPeer:self.peerID beforeID:oldOldestID markRead:NO completion:^(NSArray *messages, NSError *error) {
        self.loadingHistory = NO;
        if (error) {
            [self.historyHeader endRefreshing];
            [ZCHUD showToastWithText:error.localizedDescription ?: @"历史消息加载失败"];
            return;
        }
        [self reloadMessagesFromStore];
        [self.tableView layoutIfNeeded];
        CGFloat addedHeight = MAX(0.0, self.tableView.contentSize.height - oldContentHeight);
        self.tableView.contentOffset = CGPointMake(oldOffset.x, oldOffset.y + addedHeight);
        ZCMessage *newOldest = self.messages.count > 0 ? [self.messages objectAtIndex:0] : nil;
        self.hasMoreHistory = newOldest.messageID.length > 0 && ![newOldest.messageID isEqualToString:oldOldestID];
        [self.historyHeader endRefreshing];
        if (addedHeight < 1.0) {
            self.hasMoreHistory = NO;
            [ZCHUD showToastWithText:@"没有更早的消息了"];
        }
    }];
}

- (void)refreshTapped {
    [self fetchMessagesWithUserAction:YES initial:NO];
}

- (void)appDidBecomeActive:(NSNotification *)notification {
    if (self.isViewLoaded && self.view.window && self.initialLoadStarted) {
        [self fetchMessagesWithUserAction:NO initial:NO];
    }
}

#pragma mark - Sending

- (NSString *)draftDefaultsKey {
    NSString *account = [self service].currentUserID ?: @"default";
    return [NSString stringWithFormat:@"zchat.draft.%@.%@", account, self.peerID ?: @""];
}

- (void)restoreDraft {
    NSString *draft = [[NSUserDefaults standardUserDefaults] stringForKey:[self draftDefaultsKey]];
    if (draft.length > 0 && self.textView.text.length == 0) {
        self.textView.text = draft;
        self.inputPlaceholderLabel.hidden = YES;
        [self updateSendButtonState];
    }
}

- (void)saveDraftText:(NSString *)text {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *key = [self draftDefaultsKey];
    if (text.length > 0) [defaults setObject:text forKey:key];
    else [defaults removeObjectForKey:key];
}

- (void)textViewDidChange:(UITextView *)textView {
    self.inputPlaceholderLabel.hidden = textView.text.length > 0;
    [self saveDraftText:textView.text];
    [self updateSendButtonState];
    [self layoutContent]; // 高度随内容变化
    [self detectAtMention:textView];
}

- (void)sendTapped {
    id<ZCChatService> service = [self service];
    if (!service) {
        return;
    }
    for (ZCContact *c in service.contacts) {
        if ([c.userID isEqualToString:self.peerID] && c.banned) {
            ZCShowAlert(@"无法发送", @"该群聊已被封禁");
            return;
        }
    }
    if (service.accountMuted) {
        NSString *reason = service.muteReasonText.length > 0 ? [NSString stringWithFormat:@"\n原因：%@", service.muteReasonText] : @"";
        NSString *until = service.muteUntilText.length > 0 ? service.muteUntilText : @"—";
        ZCShowAlert(@"账号已被禁言", [NSString stringWithFormat:@"解除时间：%@%@", until, reason]);
        return;
    }
    NSString *text = self.textView.text;
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        return;
    }
    if ([self offlineSendBlocked]) {
        [self saveDraftText:text];
        return;
    }
    NSString *badWord = ZCFindForbiddenWord(text);
    if (badWord.length > 0) {
        ZCShowAlert(@"无法发送", [NSString stringWithFormat:@"内容包含「%@」，禁止发送", badWord]);
        return;
    }
    [self saveDraftText:nil];
    self.textView.text = @"";
    self.inputPlaceholderLabel.hidden = NO;
    [self updateSendButtonState];
    [self layoutContent];
    [service sendText:text toPeer:self.peerID completion:^(ZCMessage *message, NSError *error) {
        if (error) {
            ZCShowAlert(@"发送失败", error.localizedDescription ?: @"消息未能发送");
            if (self.textView.text.length == 0) {
                [self saveDraftText:text];
                self.textView.text = text;
                self.inputPlaceholderLabel.hidden = YES;
                [self updateSendButtonState];
                [self layoutContent];
            }
            return;
        }
        // The service notification performs one coalesced reload and scroll.
    }];
}

#pragma mark - Image sending/viewing

- (void)imageButtonTapped {
    if ([self offlineSendBlocked]) return;
    [self.view endEditing:YES];
    self.imageFlowActive = YES;
    [self updateAttachmentPanelAppearance];
    self.pickerPurpose = ZCPickerPurposeSendImage;
    UIActionSheet *sheet = nil;
    if ([UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
        sheet = [[UIActionSheet alloc] initWithTitle:@"发送图片"
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"拍照", @"从相册选择", nil];
    } else {
        sheet = [[UIActionSheet alloc] initWithTitle:@"发送图片"
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"从相册选择", nil];
    }
    sheet.tag = kZCActionSheetTagImageSource;
    ZCShowActionSheet(sheet, self.view);
}

- (void)moreTapped {
    [self.view endEditing:YES];
    BOOL isGroup = ZCIsGroupChatKey(self.peerID);
    UIActionSheet *sheet = nil;
    if (isGroup) {
        sheet = [[UIActionSheet alloc] initWithTitle:@"更多操作"
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"修改我的头像", @"修改群头像", nil];
    } else {
        sheet = [[UIActionSheet alloc] initWithTitle:@"更多操作"
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"修改我的头像", @"删除聊天记录", nil];
    }
    sheet.tag = kZCActionSheetTagMore;
    ZCShowActionSheet(sheet, self.view);
}

- (void)showAvatarSourceSheetWithTitle:(NSString *)title {
    UIActionSheet *sheet = nil;
    if ([UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) {
        sheet = [[UIActionSheet alloc] initWithTitle:title
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"拍照", @"从相册选择", nil];
    } else {
        sheet = [[UIActionSheet alloc] initWithTitle:title
                                            delegate:self
                                   cancelButtonTitle:@"取消"
                                  destructiveButtonTitle:nil
                                   otherButtonTitles:@"从相册选择", nil];
    }
    sheet.tag = kZCActionSheetTagAvatarSource;
    ZCShowActionSheet(sheet, self.view);
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex < 0 || buttonIndex >= actionSheet.numberOfButtons) return;
    if (actionSheet.tag == kZCActionSheetTagConfirmChatDelete) {
        if (buttonIndex != actionSheet.cancelButtonIndex) [self sendChatDeleteRequest];
        return;
    }
    if (actionSheet.tag == kZCActionSheetTagChatDeleteCard) {
        NSString *btnTitle = [actionSheet buttonTitleAtIndex:buttonIndex];
        NSString *cardMsgID = self.pendingChatDeleteCardMessageID;
        self.pendingChatDeleteCardMessageID = nil;
        if (buttonIndex != actionSheet.cancelButtonIndex && cardMsgID.length > 0) {
            if ([btnTitle isEqualToString:@"同意删除聊天记录"] || [btnTitle isEqualToString:@"拒绝"]) {
                [self respondChatDeleteCardWithMessageID:cardMsgID accept:[btnTitle isEqualToString:@"同意删除聊天记录"]];
            }
        }
        return;
    }
    if (actionSheet.tag == kZCActionSheetTagGroupInvite) {
        NSString *title = [actionSheet buttonTitleAtIndex:buttonIndex];
        NSDictionary *card = self.pendingInviteCard;
        self.pendingInviteCard = nil;
        if ([title isEqualToString:@"同意加入群聊"] && card) {
            [self acceptGroupInviteCard:card];
        }
        return;
    }
    if (actionSheet.tag == kZCActionSheetTagReportReason) {
        if (buttonIndex == actionSheet.cancelButtonIndex) return;
        NSString *reason = [actionSheet buttonTitleAtIndex:buttonIndex] ?: @"";
        id<ZCChatService> service = [self service];
        NSString *mid = self.reportMessageID;
        if (!service || mid.length == 0) return;
        [ZCHUD showWithText:@"正在提交举报…"];
        [service reportMessageWithID:mid chatType:(ZCIsGroupChatKey(self.peerID) ? @"group" : @"private") reason:reason completion:^(NSError *error) {
            [ZCHUD hide];
            if (error) ZCShowAlert(@"举报失败", error.localizedDescription ?: @"请稍后重试");
            else [ZCHUD showToastWithText:@"举报已提交"];
        }];
        return;
    }
    if (actionSheet.tag == kZCActionSheetTagMessage) {
        if (buttonIndex != actionSheet.cancelButtonIndex) {
            [self handleMessageActionWithTitle:[actionSheet buttonTitleAtIndex:buttonIndex]];
        } else {
            self.pendingActionMessage = nil;
        }
        return;
    }
    if (actionSheet.tag == kZCActionSheetTagImageSource && buttonIndex == actionSheet.cancelButtonIndex) {
        self.imageFlowActive = NO;
        [self updateAttachmentPanelAppearance];
        return;
    }
    NSString *title = [actionSheet buttonTitleAtIndex:buttonIndex];
    if (actionSheet.tag == kZCActionSheetTagMore) {
        if ([title isEqualToString:@"修改我的头像"]) {
            self.pickerPurpose = ZCPickerPurposeUserAvatar;
            [self showAvatarSourceSheetWithTitle:@"修改我的头像"];
        } else if ([title isEqualToString:@"修改群头像"]) {
            self.pickerPurpose = ZCPickerPurposeGroupAvatar;
            [self showAvatarSourceSheetWithTitle:@"修改群头像"];
        } else if ([title isEqualToString:@"删除聊天记录"]) {
            [self confirmRequestChatDelete];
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
    picker.allowsEditing = (self.pickerPurpose != ZCPickerPurposeSendImage);
    ZCPresentModalController(self, picker, YES);
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *image = [info objectForKey:UIImagePickerControllerEditedImage];
    if (!image) {
        image = [info objectForKey:UIImagePickerControllerOriginalImage];
    }
    NSInteger purpose = self.pickerPurpose;
    ZCDismissModalController(picker, YES, ^{
        if (purpose == ZCPickerPurposeSendImage) {
            self.imageFlowActive = NO;
            [self setAttachmentPanelVisible:NO emojiVisible:NO animated:NO];
        }
        if (!image) {
            return;
        }
        if (purpose == ZCPickerPurposeSendImage) {
            [self sendPickedImage:image];
        } else {
            [self sendPickedAvatar:image group:(purpose == ZCPickerPurposeGroupAvatar)];
        }
    });
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    BOOL wasSendingImage = self.pickerPurpose == ZCPickerPurposeSendImage;
    ZCDismissModalController(picker, YES, ^{
        if (wasSendingImage) {
            self.imageFlowActive = NO;
            [self setAttachmentPanelVisible:NO emojiVisible:NO animated:NO];
        }
    });
}

- (void)sendPickedImage:(UIImage *)image {
    id<ZCChatService> service = [self service];
    if (!service) return;
    NSString *peerID = self.peerID;
    [ZCHUD showWithText:@"正在处理图片…"];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            // Keep the original size/quality policy, but do not run ImageIO and
            // JPEG compression on the main thread of a single-core device.
            NSData *data = [ZCImageLoader jpegDataForImage:image maxPixelSize:1280.0 quality:0.78];
            NSString *localPath = data.length > 0 && data.length <= 20 * 1024 * 1024
                ? [ZCImageLoader saveUploadImageData:data] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                [ZCHUD hide];
                if (data.length == 0) {
                    ZCShowAlert(@"发送失败", @"无法读取所选图片");
                    return;
                }
                if (data.length > 20 * 1024 * 1024) {
                    ZCShowAlert(@"发送失败", @"图片过大，请换一张较小的图片");
                    return;
                }
                if (localPath.length == 0) {
                    ZCShowAlert(@"发送失败", @"无法保存图片");
                    return;
                }
                [service sendImageData:data localPath:localPath toPeer:peerID completion:^(ZCMessage *message, NSError *error) {
                    if (error) {
                        if ([[ZCChatClient sharedClient].mode isEqualToString:ZCModeOnline] && !service.sessionOnline) {
                            [ZCHUD showToastWithText:@"网络未连接，图片未能发送"];
                        } else {
                            ZCShowAlert(@"发送失败", error.localizedDescription ?: @"图片未能发送");
                        }
                        return;
                    }
                    // The service notification performs one coalesced reload and scroll.
                }];
            });
        }
    });
}

- (void)sendPickedAvatar:(UIImage *)image group:(BOOL)isGroup {
    id<ZCChatService> service = [self service];
    if (!service) {
        return;
    }
    NSData *data = [ZCImageLoader jpegDataForImage:image maxPixelSize:512.0 quality:0.82];
    if (data.length == 0) {
        ZCShowAlert(@"上传失败", @"无法读取所选图片");
        return;
    }
    if (data.length > 10 * 1024 * 1024) {
        ZCShowAlert(@"上传失败", @"图片过大，请换一张较小的图片");
        return;
    }
    NSString *localPath = [ZCImageLoader saveUploadImageData:data];
    if (localPath.length == 0) {
        ZCShowAlert(@"上传失败", @"无法保存图片");
        return;
    }
    [ZCHUD showWithText:@"正在上传头像…"];
    ZCAvatarCompletion completion = ^(NSString *avatarURL, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"上传失败", error.localizedDescription ?: @"头像未能上传");
            return;
        }
        ZCShowAlert(@"头像已更新", isGroup ? @"群头像修改成功" : @"个人头像修改成功");
        [self reloadMessagesFromStore];
    };
    if (isGroup) {
        NSString *groupID = ZCChatIDFromKey(self.peerID);
        [service uploadGroupAvatarData:data groupID:groupID localPath:localPath completion:completion];
    } else {
        [service uploadAvatarData:data localPath:localPath completion:completion];
    }
}

- (void)tableViewTapped:(UITapGestureRecognizer *)gesture {
    if (self.attachmentPanelVisible) {
        [self setAttachmentPanelVisible:NO emojiVisible:NO animated:YES];
    }
    if (self.memberPanelVisible) {
        return;
    }
    CGPoint point = [gesture locationInView:self.tableView];
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:point];
    if (!indexPath || indexPath.row >= (NSInteger)self.messages.count) {
        [self.view endEditing:YES];
        return;
    }
    ZCMessage *message = self.messages[(NSUInteger)indexPath.row];
    NSDictionary *delChatCard = message.recalled ? nil : ZCChatDeleteCardDictionary(message.text);
    if (delChatCard) {
        [self.view endEditing:YES];
        [self openDelChatCardForMessage:message];
        return;
    }
    NSDictionary *inviteCard = message.recalled ? nil : ZCGroupInviteCardDictionary(message.text);
    if (inviteCard) {
        [self.view endEditing:YES];
        [self openGroupInviteCard:inviteCard];
        return;
    }
    NSDictionary *juboCard = message.recalled ? nil : ZCJuboCardDictionary(message.text);
    if (juboCard) {
        [self.view endEditing:YES];
        ZCJuboDetailViewController *detail = [[ZCJuboDetailViewController alloc] initWithPostID:ZCStringValue(juboCard[@"id"])];
        [self.navigationController pushViewController:detail animated:YES];
        return;
    }
    NSDictionary *miniCard = message.recalled ? nil : ZCMiniAppCardDictionary(message.text);
    if (miniCard) {
        [self.view endEditing:YES];
        ZCMiniAppRunnerViewController *runner = [[ZCMiniAppRunnerViewController alloc] initWithAppInfo:miniCard isMine:NO];
        [self.navigationController pushViewController:runner animated:YES];
        return;
    }
    NSString *appURLString = message.recalled ? nil : ZCAppDogeAppURLString(message.text, message.msgType);
    if (appURLString.length > 0) {
        [self.view endEditing:YES];
        NSURL *URL = [NSURL URLWithString:appURLString];
        if (URL) {
            [[UIApplication sharedApplication] openURL:URL];
        }
        return;
    }
    if (!message.recalled && ZCIsVoiceMessage(message.msgType, message.text)) {
        [self.view endEditing:YES];
        [self toggleVoicePlaybackForMessage:message];
        return;
    }
    if (message.recalled || ![message.msgType isEqualToString:@"image"]) {
        [self.view endEditing:YES];
        return;
    }
    NSString *content = message.text;
    if (content.length == 0) {
        return;
    }
    ZCImageViewerController *viewer = [[ZCImageViewerController alloc] initWithContent:content title:self.peerName];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:viewer];
    ZCApplyNavigationBarAppearance(nav.navigationBar);
    ZCPresentModalController(self, nav, YES);
}

#pragma mark - Notifications

- (void)scheduleMessageReloadAndScroll {
    if (self.messageReloadScheduled) return;
    self.messageReloadScheduled = YES;
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    dispatch_async(dispatch_get_main_queue(), ^{
        ZCChatViewController *strongSelf = [weakSelf object];
        if (!strongSelf) return;
        strongSelf.messageReloadScheduled = NO;
        BOOL nearBottom = [strongSelf isNearBottom];
        CGPoint offset = strongSelf.tableView.contentOffset;
        [strongSelf reloadMessagesFromStore];
        if (nearBottom) {
            [strongSelf scrollToBottomAnimated:YES];
        } else {
            strongSelf.tableView.contentOffset = offset;
        }
    });
}

- (void)messagesDidChange:(NSNotification *)notification {
    NSString *peerID = ZCStringValue(notification.userInfo[ZCPeerIDKey]);
    if (peerID.length > 0 && ![peerID isEqualToString:self.peerID]) {
        return;
    }
    [self scheduleMessageReloadAndScroll];
}

- (void)connectionDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateConnectionBanner];
        [self updateSendButtonState];
        id<ZCChatService> service = [self service];
        if (service && service.sessionOnline && self.needsSessionOnlineSync && !self.refreshing) {
            self.needsSessionOnlineSync = NO;
            [self fetchMessagesWithUserAction:NO initial:NO];
        }
    });
}

- (void)storeDidLoad:(NSNotification *)notification {
    (void)notification;
    if ([NSThread isMainThread]) {
        [self reloadMessagesFromStore];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reloadMessagesFromStore];
        });
    }
}

#pragma mark - Keyboard

- (void)keyboardWillShow:(NSNotification *)notification {
    if (self.attachmentPanelVisible) {
        [self setAttachmentPanelVisible:NO emojiVisible:NO animated:NO];
    }
    NSValue *frameValue = notification.userInfo[UIKeyboardFrameEndUserInfoKey];
    CGRect keyboardFrame = CGRectZero;
    if ([frameValue isKindOfClass:[NSValue class]]) {
        [frameValue getValue:&keyboardFrame];
    }
    keyboardFrame = [self.view convertRect:keyboardFrame fromView:nil];
    CGFloat covered = MAX(0.0, self.view.bounds.size.height - CGRectGetMinY(keyboardFrame));
    self.keyboardHeight = covered;
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    UIViewAnimationCurve curve = [notification.userInfo[UIKeyboardAnimationCurveUserInfoKey] integerValue];
    // 把滚动放在键盘动画块内同步完成，避免键盘停稳后列表才慢半拍跳动。
    [UIView animateWithDuration:duration
                          delay:0.0
                        options:(UIViewAnimationOptions)(curve << 16) | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
                         [self layoutContent];
                         [self.tableView layoutIfNeeded];
                         NSInteger rows = [self.tableView numberOfRowsInSection:0];
                         if (self.messages.count > 0 && rows > 0 && self.messages.count <= rows && self.tableView.bounds.size.height > 1.0) {
                             NSIndexPath *last = [NSIndexPath indexPathForRow:(NSInteger)self.messages.count - 1 inSection:0];
                             [self.tableView scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:NO];
                         }
                     }
                     completion:nil];
}

- (void)keyboardWillHide:(NSNotification *)notification {
    BOOL nearBottom = [self isNearBottom];
    self.keyboardHeight = 0;
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    UIViewAnimationCurve curve = [notification.userInfo[UIKeyboardAnimationCurveUserInfoKey] integerValue];
    [UIView animateWithDuration:duration
                          delay:0.0
                        options:(UIViewAnimationOptions)(curve << 16) | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
                         [self layoutContent];
                         [self.tableView layoutIfNeeded];
                         NSInteger rows = [self.tableView numberOfRowsInSection:0];
                         if (nearBottom && self.messages.count > 0 && rows > 0 && self.messages.count <= rows && self.tableView.bounds.size.height > 1.0) {
                             NSIndexPath *last = [NSIndexPath indexPathForRow:(NSInteger)self.messages.count - 1 inSection:0];
                             [self.tableView scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:NO];
                         }
                     }
                     completion:nil];
}

#pragma mark - UITableView

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView == self.tableView) {
        [self.historyHeader scrollViewDidScroll:scrollView];
    }
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (scrollView == self.tableView) {
        [self.historyHeader scrollViewDidEndDragging:scrollView willDecelerate:decelerate];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (tableView == self.memberTableView) {
        return (NSInteger)self.filteredGroupMembers.count;
    }
    return (NSInteger)self.messages.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (tableView == self.memberTableView) {
        return 40.0;
    }
    if (indexPath.row >= (NSInteger)self.messages.count) {
        return 44.0;
    }
    CGFloat width = self.tableView.bounds.size.width;
    if (width <= 0) {
        width = self.view.bounds.size.width;
    }
    ZCMessage *message = self.messages[(NSUInteger)indexPath.row];
    NSString *currentUserID = [self service].currentUserID;
    BOOL outgoing = [message isOutgoingForUser:currentUserID];
    BOOL isGroup = ZCIsGroupChatKey(self.peerID);
    // UITableView asks for every row's height on each reload. Cache the full
    // measurement key, including content and delivery state, rather than
    // recalculating wrapping and AppDoge detection for the whole history.
    NSString *heightKey = [NSString stringWithFormat:@"%@-%ld-%lx-%.1f-%d%d%d%d%d",
                           message.messageID ?: @"", (long)message.clientSeq,
                           (unsigned long)[[message displayText] hash], width,
                           outgoing ? 1 : 0, isGroup ? 1 : 0, message.recalled ? 1 : 0,
                           message.pending ? 1 : 0, message.failed ? 1 : 0];
    NSNumber *cached = [self.rowHeightCache objectForKey:heightKey];
    if (cached) return [cached doubleValue];
    CGFloat height = [ZCMessageCell cellHeightForMessage:message
                                                   width:width
                                                outgoing:outgoing
                                                 isGroup:isGroup];
    [self.rowHeightCache setObject:@(height) forKey:heightKey];
    return height;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (tableView == self.memberTableView) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCMemberCell"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCMemberCell"];
            cell.backgroundColor = [UIColor clearColor];
        }
        if ((NSUInteger)indexPath.row < self.filteredGroupMembers.count) {
            ZCContact *member = self.filteredGroupMembers[(NSUInteger)indexPath.row];
            cell.textLabel.text = member.displayName.length > 0 ? member.displayName : member.username;
        }
        cell.textLabel.textColor = ZCTextColor();
        cell.textLabel.font = [UIFont systemFontOfSize:15.0];
        return cell;
    }
    ZCMessageCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZCMessageCell"];
    if (!cell) {
        cell = [[ZCMessageCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"ZCMessageCell"];
    }
    if ((NSUInteger)indexPath.row >= self.messages.count) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    }
    ZCMessage *message = self.messages[(NSUInteger)indexPath.row];
    id<ZCChatService> service = [self service];
    NSString *currentUserID = service.currentUserID;
    BOOL outgoing = [message isOutgoingForUser:currentUserID];
    BOOL isGroup = ZCIsGroupChatKey(self.peerID);
    NSString *avatarPath = nil;
    NSString *avatarName = nil;
    if (outgoing) {
        avatarPath = service.currentUserAvatar;
        if (avatarPath.length == 0) {
            avatarPath = message.senderAvatar;
        }
        avatarName = service.currentUsername.length > 0 ? service.currentUsername : @"我";
    } else {
        avatarPath = message.senderAvatar;
        if (isGroup) {
            avatarName = message.senderName.length > 0 ? message.senderName : @"群成员";
        } else {
            if (avatarPath.length == 0) {
                avatarPath = self.peerAvatarPath;
            }
            avatarName = message.senderName.length > 0 ? message.senderName : (self.peerName.length > 0 ? self.peerName : self.peerID);
        }
    }
    cell.actionDelegate = self;
    [cell configureWithMessage:message
                      outgoing:outgoing
                       isGroup:isGroup
                    avatarPath:avatarPath
                    avatarName:avatarName];
    if (ZCIsVoiceMessage(message.msgType, message.text)) {
        [cell updateVoicePlaybackState:[self voicePlaybackStateForMessage:message]];
    }
    return cell;
}

#pragma mark - 群聊 @ 成员选择

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (tableView != self.memberTableView) return;
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ((NSUInteger)indexPath.row >= self.filteredGroupMembers.count) return;
    ZCContact *member = self.filteredGroupMembers[(NSUInteger)indexPath.row];
    NSString *name = member.displayName.length > 0 ? member.displayName : member.username;
    if (name.length == 0) return;
    NSString *text = self.textView.text ?: @"";
    if ([text hasSuffix:@"@"]) {
        self.textView.text = [text stringByAppendingFormat:@"%@ ", name];
    } else {
        self.textView.text = [text stringByAppendingFormat:@"@%@ ", name];
    }
    self.inputPlaceholderLabel.hidden = YES;
    self.memberPanelDismissed = YES;
    [self closeMemberPanel];
    [self updateSendButtonState];
    [self layoutContent];
    [self.textView becomeFirstResponder];
}

- (void)setupMemberPanel {
    CGFloat width = self.view.bounds.size.width;
    self.memberPanel = [[UIView alloc] initWithFrame:CGRectMake(0, self.view.bounds.size.height, width, 240.0)];
    self.memberPanel.backgroundColor = ZCSurfaceColor();
    self.memberPanel.hidden = YES;

    self.memberSearchField = [[UITextField alloc] initWithFrame:CGRectMake(10.0, 8.0, width - 20.0 - 58.0, 30.0)];
    self.memberSearchField.placeholder = @"搜索成员";
    self.memberSearchField.font = [UIFont systemFontOfSize:14.0];
    self.memberSearchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.memberSearchField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.memberSearchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.memberSearchField.returnKeyType = UIReturnKeySearch;
    [self.memberSearchField addTarget:self action:@selector(memberSearchChanged:) forControlEvents:UIControlEventEditingChanged];
    [self.memberPanel addSubview:self.memberSearchField];

    UIButton *closeButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    closeButton.frame = CGRectMake(width - 10.0 - 52.0, 6.0, 52.0, 32.0);
    [closeButton setTitle:@"关闭" forState:UIControlStateNormal];
    [closeButton addTarget:self action:@selector(memberPanelCloseTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.memberPanel addSubview:closeButton];

    self.memberTableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 44.0, width, 196.0) style:UITableViewStylePlain];
    self.memberTableView.backgroundColor = [UIColor clearColor];
    self.memberTableView.separatorColor = ZCSeparatorColor();
    self.memberTableView.dataSource = self;
    self.memberTableView.delegate = self;
    self.memberTableView.rowHeight = 40.0;
    [self.memberPanel addSubview:self.memberTableView];

    [self.view addSubview:self.memberPanel];
}

- (void)detectAtMention:(UITextView *)textView {
    if (!ZCIsGroupChatKey(self.peerID)) return;
    NSString *text = textView.text ?: @"";
    BOOL trailingAt = text.length > 0 && [text hasSuffix:@"@"];
    if (trailingAt) {
        // 新输入的 @ 才自动弹出；用户手动关闭后不打扰
        if (self.memberPanelDismissed) return;
        [self showMemberPanel];
    } else if (self.memberPanelVisible) {
        // @ 被删掉则收起（手动关闭的面板保持关闭）
        self.memberPanelDismissed = NO;
        [self closeMemberPanel];
    }
}

- (void)showMemberPanel {
    self.memberPanelVisible = YES;
    self.memberPanel.hidden = NO;
    self.filteredGroupMembers = self.groupMembers ?: @[];
    [self.memberTableView reloadData];
    [self layoutContent];
    if (!self.groupMembers && !self.memberPanelLoading) {
        id<ZCChatService> service = [self service];
        self.memberPanelLoading = YES;
        [service fetchGroupMembersWithGroupID:ZCChatIDFromKey(self.peerID) completion:^(NSArray *members, NSError *error) {
            self.memberPanelLoading = NO;
            self.groupMembers = members ?: @[];
            [self memberSearchChanged:self.memberSearchField];
        }];
    }
}

- (void)memberPanelCloseTapped {
    self.memberPanelDismissed = YES;
    [self closeMemberPanel];
}

- (void)closeMemberPanel {
    self.memberPanelVisible = NO;
    self.memberPanel.hidden = YES;
    [self.memberSearchField resignFirstResponder];
    [self layoutContent];
}

- (void)memberSearchChanged:(UITextField *)field {
    NSString *query = [field.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    if (query.length == 0) {
        self.filteredGroupMembers = self.groupMembers ?: @[];
    } else {
        NSMutableArray *result = [NSMutableArray array];
        for (ZCContact *member in self.groupMembers) {
            NSString *name = member.displayName.length > 0 ? member.displayName : member.username;
            if ([name rangeOfString:query options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [member.username rangeOfString:query options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [result addObject:member];
            }
        }
        self.filteredGroupMembers = result;
    }
    [self.memberTableView reloadData];
}

// 长按他人头像直接插入 @
- (void)messageCellDidLongPressAvatar:(ZCMessageCell *)cell {
    if (!ZCIsGroupChatKey(self.peerID)) return;
    NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
    if (!indexPath || (NSUInteger)indexPath.row >= self.messages.count) return;
    ZCMessage *message = self.messages[(NSUInteger)indexPath.row];
    if ([message isOutgoingForUser:[self service].currentUserID]) return;
    NSString *name = message.senderName.length > 0 ? message.senderName : @"";
    if (name.length == 0) return;
    self.textView.text = [self.textView.text stringByAppendingFormat:@"@%@ ", name];
    self.inputPlaceholderLabel.hidden = YES;
    [self updateSendButtonState];
    [self layoutContent];
    [self.textView becomeFirstResponder];
}

- (void)confirmRequestChatDelete {
    if (ZCIsGroupChatKey(self.peerID)) {
        [ZCHUD showToastWithText:@"群聊暂不支持删除聊天记录"];
        return;
    }
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"删除聊天记录会将您与对方的聊天记录全部删除，需要对方同意"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                         destructiveButtonTitle:@"发送删除请求"
                                              otherButtonTitles:nil];
    sheet.tag = kZCActionSheetTagConfirmChatDelete;
    ZCShowActionSheet(sheet, self.view);
}

- (void)sendChatDeleteRequest {
    id<ZCChatService> service = [self service];
    if (!service) return;
    [ZCHUD showWithText:@"正在发送请求…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service requestChatDeleteWithPeerID:self.peerID completion:^(NSError *error) {
        ZCChatViewController *strongSelf = [weakSelf object];
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"发送删除请求失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        if (strongSelf) [strongSelf reloadMessagesFromStore];
        [ZCHUD showToastWithText:@"已发送删除请求，等待对方同意"];
    }];
}

- (void)openDelChatCardForMessage:(ZCMessage *)message {
    NSDictionary *card = ZCChatDeleteCardDictionary(message.text);
    if (!card) return;
    NSString *state = ZCStringValue(card[@"state"]);
    if ([state isEqualToString:@"done"]) { [ZCHUD showToastWithText:@"聊天记录已删除"]; return; }
    if ([state isEqualToString:@"refused"]) { [ZCHUD showToastWithText:@"对方拒绝了删除请求"]; return; }
    if (![state isEqualToString:@"pending"]) { [ZCHUD showToastWithText:@"这条请求已失效"]; return; }
    NSString *myID = ZCStringValue([self service].currentUserID);
    if (![ZCStringValue(card[@"to"]) isEqualToString:myID]) {
        [ZCHUD showToastWithText:@"已发送删除请求，等待对方同意"];
        return;
    }
    self.pendingChatDeleteCardMessageID = message.messageID;
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"对方请求删除全部聊天记录"
                                                      delegate:self
                                             cancelButtonTitle:@"取消"
                                        destructiveButtonTitle:@"同意删除聊天记录"
                                             otherButtonTitles:@"拒绝", nil];
    sheet.tag = kZCActionSheetTagChatDeleteCard;
    ZCShowActionSheet(sheet, self.view);
}

- (void)respondChatDeleteCardWithMessageID:(NSString *)messageID accept:(BOOL)accept {
    id<ZCChatService> service = [self service];
    if (!service) return;
    [ZCHUD showWithText:@"正在处理…"];
    ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
    [service respondChatDeleteWithMessageID:messageID accept:accept completion:^(NSError *error) {
        ZCChatViewController *strongSelf = [weakSelf object];
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"操作失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        if (strongSelf) [strongSelf reloadMessagesFromStore];
        [ZCHUD showToastWithText:accept ? @"已同意，聊天记录将删除" : @"已拒绝该请求"];
    }];
}

- (void)openGroupInviteCard:(NSDictionary *)card {
    NSString *gidString = [NSString stringWithFormat:@"%@", card[@"gid"] ?: @0];
    NSString *name = ZCStringValue(card[@"name"]);
    if (name.length == 0) name = @"群聊";
    NSString *groupKey = ZCGroupChatKey(gidString);
    id<ZCChatService> service = [self service];
    for (ZCContact *contact in service.contacts) {
        if ([contact.userID isEqualToString:groupKey] && contact.isMember) {
            ZCShowAlert(@"已在群聊中", [NSString stringWithFormat:@"你已经在群聊「%@」中", name]);
            return;
        }
    }
    self.pendingInviteCard = card;
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:(ZCStringValue(card[@"from_name"]).length > 0 ? [NSString stringWithFormat:@"%@ 邀请你加入群聊", ZCStringValue(card[@"from_name"])] : @"邀请你加入群聊")
                                                        delegate:self
                                               cancelButtonTitle:@"取消"
                                          destructiveButtonTitle:nil
                                               otherButtonTitles:@"同意加入群聊", @"拒绝", nil];
    sheet.tag = kZCActionSheetTagGroupInvite;
    ZCShowActionSheet(sheet, self.view);
}

- (void)acceptGroupInviteCard:(NSDictionary *)card {
    id<ZCChatService> service = [self service];
    if (!service) return;
    NSString *gid = [NSString stringWithFormat:@"%@", card[@"gid"] ?: @0];
    [ZCHUD showWithText:@"正在加入群聊…"];
    [service acceptGroupInviteWithGroupID:gid completion:^(ZCContact *group, BOOL already, NSError *error) {
        [ZCHUD hide];
        if (error) {
            ZCShowAlert(@"加入群聊失败", error.localizedDescription ?: @"请稍后重试");
            return;
        }
        if (already) {
            ZCShowAlert(@"提示", @"你已经在群里了");
            return;
        }
        [ZCHUD showToastWithText:@"已加入群聊"];
    }];
}

#pragma mark - Message actions

- (void)messageCellDidLongPress:(ZCMessageCell *)cell {
    NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
    if (!indexPath || (NSUInteger)indexPath.row >= self.messages.count) {
        return;
    }
    ZCMessage *message = self.messages[(NSUInteger)indexPath.row];
    if (message.recalled || message.pending) {
        return;
    }
    self.pendingActionMessage = message;

    if (message.failed) {
        UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"这条消息发送失败"
                                                            delegate:self
                                                   cancelButtonTitle:@"取消"
                                                  destructiveButtonTitle:@"删除"
                                                   otherButtonTitles:nil];
        sheet.tag = kZCActionSheetTagMessage;
        ZCShowActionSheet(sheet, self.view);
        return;
    }

    id<ZCChatService> service = [self service];
    NSString *currentUserID = service.currentUserID;
    BOOL outgoing = [message isOutgoingForUser:currentUserID];
    BOOL isGroup = ZCIsGroupChatKey(self.peerID);

    // 撤回规则与服务端一致：自己的消息可撤；群主/管理员可撤群内他人消息
    BOOL canRecall = outgoing;
    if (!canRecall && isGroup) {
        for (ZCContact *contact in service.contacts) {
            if ([contact.userID isEqualToString:self.peerID] &&
                ([contact.role isEqualToString:@"owner"] || [contact.role isEqualToString:@"admin"])) {
                canRecall = YES;
                break;
            }
        }
    }
    BOOL isCardMessage = ZCJuboCardDictionary(message.text) != nil || ZCMiniAppCardDictionary(message.text) != nil ||
                         ZCGroupInviteCardDictionary(message.text) != nil || ZCChatDeleteCardDictionary(message.text) != nil;
    BOOL canCopy = !isCardMessage && ([message.msgType isEqualToString:@"text"] || [message.msgType isEqualToString:@"emoji"]) &&
                   [message.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length > 0;
    BOOL isImage = [message.msgType isEqualToString:@"image"];
    BOOL canReport = !outgoing && [message.messageID longLongValue] > 0;

    NSMutableArray *buttons = [NSMutableArray array];
    if (canCopy) [buttons addObject:@"复制"];
    if (isImage) [buttons addObject:@"保存图片"];
    if (canReport) [buttons addObject:@"举报"];
    if (buttons.count == 0 && !canRecall) {
        return;
    }
    UIActionSheet *sheet = [[UIActionSheet alloc] init];
    sheet.delegate = self;
    sheet.tag = kZCActionSheetTagMessage;
    for (NSString *title in buttons) {
        [sheet addButtonWithTitle:title];
    }
    if (canRecall) {
        [sheet addButtonWithTitle:@"撤回"];
        sheet.destructiveButtonIndex = sheet.numberOfButtons - 1;
    }
    [sheet addButtonWithTitle:@"取消"];
    sheet.cancelButtonIndex = sheet.numberOfButtons - 1;
    ZCShowActionSheet(sheet, self.view);
}

- (void)handleMessageActionWithTitle:(NSString *)title {
    ZCMessage *message = self.pendingActionMessage;
    self.pendingActionMessage = nil;
    if (!message || title.length == 0) {
        return;
    }
    if ([title isEqualToString:@"复制"]) {
        [UIPasteboard generalPasteboard].string = message.text ?: @"";
        [ZCHUD showToastWithText:@"已复制"];
        return;
    }
    if ([title isEqualToString:@"删除"]) {
        id<ZCChatService> service = [self service];
        if (service && [service deleteFailedMessageWithID:message.messageID peerID:self.peerID]) {
            [self reloadMessagesFromStore];
            [ZCHUD showToastWithText:@"已删除"];
        } else {
            ZCShowAlert(@"删除失败", @"只能删除本地发送失败的消息");
            [self reloadMessagesFromStore];
        }
        return;
    }
    if ([title isEqualToString:@"保存图片"]) {
        [self saveMessageImageToLibrary:message];
        return;
    }
    if ([title isEqualToString:@"举报"]) {
        self.reportMessageID = message.messageID;
        UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"选择举报理由"
                                                            delegate:self
                                                   cancelButtonTitle:@"取消"
                                              destructiveButtonTitle:nil
                                                   otherButtonTitles:@"垃圾广告", @"诈骗或诱导分享", @"辱骂或人身攻击", @"其他违规内容", nil];
        sheet.tag = kZCActionSheetTagReportReason;
        ZCShowActionSheet(sheet, self.view);
        return;
    }
    if ([title isEqualToString:@"撤回"]) {
        id<ZCChatService> service = [self service];
        if (!service) return;
        [service recallMessageWithID:message.messageID peerID:self.peerID completion:^(NSError *error) {
            if (error) {
                ZCShowAlert(@"撤回失败", error.localizedDescription ?: @"请稍后重试");
                return;
            }
            [ZCHUD showToastWithText:@"已撤回"];
        }];
    }
}

- (void)saveMessageImageToLibrary:(ZCMessage *)message {
    NSString *content = message.text ?: @"";
    if (content.length == 0) {
        [ZCHUD showToastWithText:@"图片不可用"];
        return;
    }
    [ZCHUD showWithText:@"正在保存…"];
    [[ZCImageLoader sharedLoader] loadImageForContent:content maxPixelSize:1600.0 completion:^(UIImage *image) {
        if (!image) {
            [ZCHUD hide];
            ZCShowAlert(@"保存失败", @"图片加载失败，请稍后重试");
            return;
        }
        ZCSaveImageToAlbum(image, ^(NSError *error) {
            if (error) {
                [ZCHUD hide];
                ZCShowAlert(@"保存失败", error.localizedDescription ?: @"请稍后重试");
            } else {
                [ZCHUD showToastWithText:@"已保存到相册"];
            }
        });
    }];
}

@end
