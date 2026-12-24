#import "ZCMessageCell.h"
#import "ZCUI.h"
#import "ZCQQTheme.h"
#import <QuartzCore/QuartzCore.h>
#import "ZCUtil.h"
#import "ZCImageLoader.h"
#import "ZCAppDogeIconLoader.h"
#import "ZCChatClient.h"
#import "ZCChatService.h"

static const CGFloat ZCImageBubbleSide = 150.0;
static const CGFloat ZCAvatarSide = 34.0;
static const CGFloat ZCMessageMargin = 8.0;
static const CGFloat ZCAvatarGap = 6.0;

typedef struct {
    CGRect bubbleFrame;
    CGRect contentFrame;
    CGRect avatarFrame;
    CGRect senderFrame;
    CGRect timeFrame;
    CGFloat cellHeight;
    BOOL isImage;
    BOOL isAppCard;
    BOOL isVoice;
} ZCMessageLayout;

static ZCMessageLayout ZCComputeMessageLayoutForMessage(ZCMessage *message, BOOL outgoing, BOOL isGroup, CGFloat cellWidth) {
    ZCMessageLayout layout;
    memset(&layout, 0, sizeof(layout));
    if (cellWidth <= 0) {
        cellWidth = 320.0;
    }
    BOOL recalled = message.recalled;
    BOOL image = !recalled && [message.msgType isEqualToString:@"image"];
    BOOL appCard = !recalled && ZCAppDogeAppURLString(message.text, message.msgType).length > 0;
    BOOL juboCard = !recalled && ZCJuboCardDictionary(message.text) != nil;
    BOOL miniCard = !recalled && ZCMiniAppCardDictionary(message.text) != nil;
    BOOL inviteCard = !recalled && ZCGroupInviteCardDictionary(message.text) != nil;
    BOOL delChatCard = !recalled && ZCChatDeleteCardDictionary(message.text) != nil;
    appCard = appCard || juboCard || miniCard || inviteCard || delChatCard;
    BOOL voice = !recalled && !image && ZCIsVoiceMessage(message.msgType, message.text);
    CGFloat margin = ZCMessageMargin;
    CGFloat senderHeight = (isGroup && !outgoing) ? 15.0 : 0.0;
    CGFloat top = 4.0 + senderHeight;
    CGFloat bubbleLeftInset = margin + ZCAvatarSide + ZCAvatarGap;
    CGFloat availableBubbleWidth = MAX(80.0, cellWidth - bubbleLeftInset * 2.0);
    CGFloat maxBubbleWidth = MIN(floor(cellWidth * 0.72), availableBubbleWidth);

    CGFloat avatarX = outgoing ? (cellWidth - margin - ZCAvatarSide) : margin;
    layout.avatarFrame = CGRectMake(avatarX, top, ZCAvatarSide, ZCAvatarSide);

    CGFloat bubbleWidth = 0.0;
    CGFloat bubbleHeight = 0.0;
    CGFloat bubbleX = 0.0;
    CGRect contentFrame = CGRectZero;
    if (voice) {
        NSDictionary *voiceInfo = ZCParseVoiceContent(message.text);
        NSInteger duration = voiceInfo ? [voiceInfo[@"duration"] integerValue] : 1;
        if (duration < 1) duration = 1;
        if (duration > 15) duration = 15;
        bubbleWidth = MIN(200.0, 96.0 + 6.0 * (CGFloat)duration);
        bubbleHeight = 40.0;
        bubbleX = outgoing ? (cellWidth - bubbleLeftInset - bubbleWidth) : bubbleLeftInset;
        contentFrame = CGRectMake(bubbleX + 10.0, top + 6.0, bubbleWidth - 20.0, 28.0);
    } else if (image) {
        bubbleWidth = ZCImageBubbleSide + 8.0;
        bubbleHeight = ZCImageBubbleSide + 8.0;
        bubbleX = outgoing ? (cellWidth - bubbleLeftInset - bubbleWidth) : bubbleLeftInset;
        contentFrame = CGRectMake(bubbleX + 4.0, top + 4.0, ZCImageBubbleSide, ZCImageBubbleSide);
    } else if (appCard) {
        bubbleWidth = MIN(240.0, maxBubbleWidth);
        bubbleHeight = 68.0;
        bubbleX = outgoing ? (cellWidth - bubbleLeftInset - bubbleWidth) : bubbleLeftInset;
        contentFrame = CGRectMake(bubbleX + 10.0, top + 8.0, bubbleWidth - 20.0, 52.0);
    } else {
        BOOL emoji = !recalled && [message.msgType isEqualToString:@"emoji"];
        UIFont *font = emoji ? [UIFont systemFontOfSize:24.0] : [UIFont boldSystemFontOfSize:15.0];
        CGFloat hPadding = 28.0;
        CGFloat maxTextWidth = MAX(40.0, maxBubbleWidth - hPadding);
        NSString *text = [message displayText];
        if (text.length == 0) {
            text = @" ";
        }
        CGSize textSize = [text sizeWithFont:font
                           constrainedToSize:CGSizeMake(maxTextWidth, CGFLOAT_MAX)
                               lineBreakMode:NSLineBreakByWordWrapping];
        CGFloat textWidth = MIN(maxTextWidth, MAX(1.0, ceil(textSize.width)));
        CGFloat textHeight = MAX(15.0, ceil(textSize.height));
        bubbleWidth = textWidth + hPadding;
        bubbleHeight = textHeight + 16.0;
        bubbleX = outgoing ? (cellWidth - bubbleLeftInset - bubbleWidth) : bubbleLeftInset;
        contentFrame = CGRectMake(bubbleX + 14.0, top + 8.0, textWidth, textHeight);
    }
    layout.bubbleFrame = CGRectMake(bubbleX, top, bubbleWidth, bubbleHeight);
    layout.contentFrame = contentFrame;
    layout.senderFrame = CGRectMake(bubbleLeftInset, 3.0, cellWidth - bubbleLeftInset - margin, 13.0);
    CGFloat timeY = MAX(top + bubbleHeight + 3.0, top + ZCAvatarSide + 2.0);
    layout.timeFrame = CGRectMake(margin, timeY, cellWidth - 2.0 * margin, 12.0);
    layout.cellHeight = MAX(CGRectGetMaxY(layout.timeFrame) + 6.0, top + ZCAvatarSide + 6.0);
    layout.isImage = image;
    layout.isAppCard = appCard;
    layout.isVoice = voice;
    return layout;
}

@interface ZCBubbleView : UIView
@property (nonatomic, assign) BOOL outgoing;
@property (nonatomic, assign) BOOL recalled;
@property (nonatomic, assign) BOOL imageBubble;
@property (nonatomic, strong) UIImageView *qqImageView;
@end

@implementation ZCBubbleView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _qqImageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _qqImageView.backgroundColor = [UIColor clearColor];
        _qqImageView.userInteractionEnabled = NO;
        _qqImageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_qqImageView];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.qqImageView.frame = self.bounds;
}

- (void)setImageBubble:(BOOL)imageBubble {
    _imageBubble = imageBubble;
    [self setNeedsDisplay];
}

- (void)setOutgoing:(BOOL)outgoing {
    _outgoing = outgoing;
    [self setNeedsDisplay];
}

- (void)setRecalled:(BOOL)recalled {
    _recalled = recalled;
    [self setNeedsDisplay];
}

- (void)drawGlossInPath:(UIBezierPath *)path strong:(BOOL)strong {
    // iOS 6 拟物光泽：上半球面高光
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    [path addClip];
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGFloat topAlpha = strong ? 0.22 : 0.55;
    CGFloat bottomAlpha = strong ? 0.03 : 0.08;
    if (ZCIsDarkModeEnabled()) {
        topAlpha *= 0.55;
        bottomAlpha *= 0.55;
    }
    UIColor *glossTop = [UIColor colorWithWhite:1.0 alpha:topAlpha];
    UIColor *glossBottom = [UIColor colorWithWhite:1.0 alpha:bottomAlpha];
    NSArray *colors = @[(__bridge id)glossTop.CGColor, (__bridge id)glossBottom.CGColor];
    CGFloat locations[2] = {0.0, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColors(colorSpace, (__bridge CFArrayRef)colors, locations);
    if (gradient) {
        CGContextDrawLinearGradient(context, gradient,
                                    CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMinY(self.bounds)),
                                    CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMinY(self.bounds) + CGRectGetHeight(self.bounds) * 0.55),
                                    0);
        CGGradientRelease(gradient);
    }
    CGColorSpaceRelease(colorSpace);
    CGContextRestoreGState(context);
}

- (void)drawVerticalGradientInPath:(UIBezierPath *)path topColor:(UIColor *)topColor bottomColor:(UIColor *)bottomColor {
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    [path addClip];
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[(__bridge id)topColor.CGColor, (__bridge id)bottomColor.CGColor];
    CGFloat locations[2] = {0.0, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColors(colorSpace, (__bridge CFArrayRef)colors, locations);
    if (gradient) {
        CGContextDrawLinearGradient(context, gradient,
                                    CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMinY(self.bounds)),
                                    CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMaxY(self.bounds)),
                                    0);
        CGGradientRelease(gradient);
    }
    CGColorSpaceRelease(colorSpace);
    CGContextRestoreGState(context);
}

- (void)drawRect:(CGRect)rect {
    if (!self.recalled) {
        // 原版 QQ 切图气泡；图片消息由外层 image_frame 相框承载，不再叠一层气泡底。
        self.qqImageView.hidden = self.imageBubble;
        self.qqImageView.image = ZCQQBubbleImage(self.outgoing);
        return;
    }
    self.qqImageView.hidden = YES;
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, 0.25, 0.25) cornerRadius:12.0];
    BOOL flat = ZCIsFlatStyle();
    BOOL dark = ZCIsDarkModeEnabled();
    if (self.recalled) {
        [[ZCBubbleRecalledColor() colorWithAlphaComponent:0.95] setFill];
        [path fill];
        return;
    }
    if (self.outgoing) {
        if (flat) {
            // 深色模式下自己的气泡用暗一点的蓝
            [(dark ? ZCColorFromHex(0x2A5CB8) : ZCPrimaryBlueColor()) setFill];
            [path fill];
        } else {
            // 深色模式用更沉稳的暗蓝，避免夜晚刺眼
            UIColor *top = dark ? ZCColorFromHex(0x3567C4) : ZCColorFromHex(0x5A9CFF);
            UIColor *bottom = dark ? ZCColorFromHex(0x22448F) : ZCColorFromHex(0x2670E8);
            [self drawVerticalGradientInPath:path topColor:top bottomColor:bottom];
            [self drawGlossInPath:path strong:YES];
        }
    } else {
        if (flat) {
            [ZCBubbleIncomingColor() setFill];
            [path fill];
        } else {
            UIColor *top = dark ? ZCColorFromHex(0x353538) : [UIColor whiteColor];
            UIColor *bottom = dark ? ZCColorFromHex(0x28282A) : ZCColorFromHex(0xF0F1F3);
            [self drawVerticalGradientInPath:path topColor:top bottomColor:bottom];
            [self drawGlossInPath:path strong:NO];
        }
        [ZCBubbleBorderColor() setStroke];
        path.lineWidth = 0.5;
        [path stroke];
    }
}

@end

@interface ZCMessageCell ()
@property (nonatomic, strong) ZCBubbleView *bubbleView;
@property (nonatomic, strong) UIImageView *imageFrameView;
@property (nonatomic, strong) UILabel *avatarLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, copy) NSString *currentAvatarPath;
@property (nonatomic, strong) UILabel *messageLabel;
@property (nonatomic, strong) UILabel *senderLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIImageView *messageImageView;
@property (nonatomic, strong) UIActivityIndicatorView *imageSpinner;
@property (nonatomic, strong) UILabel *imageHintLabel;
@property (nonatomic, strong) UIView *appCardView;
@property (nonatomic, strong) UILabel *appIconLabel;
@property (nonatomic, strong) UIImageView *appIconImageView;
@property (nonatomic, copy) NSString *currentAppIconPath;
@property (nonatomic, strong) UILabel *appNameLabel;
@property (nonatomic, strong) UILabel *appSubtitleLabel;
@property (nonatomic, strong) UIView *voiceView;
@property (nonatomic, strong) UILabel *voicePlayLabel;
@property (nonatomic, strong) UILabel *voiceBarsLabel;
@property (nonatomic, strong) UILabel *voiceDurationLabel;
@property (nonatomic, assign) NSInteger voicePlaybackState;
@property (nonatomic, strong) ZCMessage *message;
@property (nonatomic, copy) NSString *currentImageContent;
@property (nonatomic, assign) BOOL outgoing;
@property (nonatomic, assign) BOOL isGroup;
// 复用最近一次计算好的布局，避免同一宽度下重复测量文本
@property (nonatomic, assign) ZCMessageLayout cachedLayout;
@property (nonatomic, assign) CGFloat cachedLayoutWidth;
@property (nonatomic, assign) BOOL hasCachedLayout;
@end

@implementation ZCMessageCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _avatarLabel = [[UILabel alloc] init];
        _avatarLabel.backgroundColor = ZCAvatarColorForName(@"?");
        _avatarLabel.textColor = [UIColor whiteColor];
        _avatarLabel.font = [UIFont boldSystemFontOfSize:14.0];
        _avatarLabel.textAlignment = NSTextAlignmentCenter;
        _avatarLabel.layer.cornerRadius = 5.0;
        _avatarLabel.layer.masksToBounds = YES;
        [self.contentView addSubview:_avatarLabel];

        _avatarImageView = [[UIImageView alloc] init];
        _avatarImageView.backgroundColor = [UIColor clearColor];
        _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarImageView.layer.cornerRadius = 5.0;
        _avatarImageView.layer.masksToBounds = YES;
        _avatarImageView.hidden = YES;
        [self.contentView addSubview:_avatarImageView];

        _bubbleView = [[ZCBubbleView alloc] init];
        _bubbleView.backgroundColor = [UIColor clearColor];
        _bubbleView.userInteractionEnabled = NO;
        [self.contentView addSubview:_bubbleView];

        _senderLabel = [[UILabel alloc] init];
        _senderLabel.backgroundColor = [UIColor clearColor];
        _senderLabel.textColor = ZCMutedTextColor();
        _senderLabel.font = [UIFont systemFontOfSize:11.0];
        _senderLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _senderLabel.hidden = YES;
        [self.contentView addSubview:_senderLabel];

        _messageLabel = [[UILabel alloc] init];
        _messageLabel.backgroundColor = [UIColor clearColor];
        _messageLabel.font = [UIFont systemFontOfSize:15.0];
        _messageLabel.numberOfLines = 0;
        _messageLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _messageLabel.userInteractionEnabled = NO;
        [self.contentView addSubview:_messageLabel];

        _messageImageView = [[UIImageView alloc] init];
        _messageImageView.backgroundColor = [UIColor colorWithWhite:0.92 alpha:1.0];
        _messageImageView.contentMode = UIViewContentModeScaleAspectFit;
        _messageImageView.layer.cornerRadius = 2.0;
        _messageImageView.layer.masksToBounds = YES;
        _messageImageView.userInteractionEnabled = NO;
        _messageImageView.hidden = YES;
        [self.contentView addSubview:_messageImageView];

        // QQ 原版白边相框垫在图片底下（中心不透明白色，不能盖在图片上）
        _imageFrameView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _imageFrameView.image = ZCQQImageFrameImage();
        _imageFrameView.backgroundColor = [UIColor clearColor];
        _imageFrameView.userInteractionEnabled = NO;
        _imageFrameView.hidden = YES;
        [self.contentView insertSubview:_imageFrameView belowSubview:_messageImageView];

        _imageSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        _imageSpinner.hidesWhenStopped = YES;
        _imageSpinner.hidden = YES;
        [self.contentView addSubview:_imageSpinner];

        _imageHintLabel = [[UILabel alloc] init];
        _imageHintLabel.backgroundColor = [UIColor clearColor];
        _imageHintLabel.textColor = ZCMutedTextColor();
        _imageHintLabel.font = [UIFont systemFontOfSize:12.0];
        _imageHintLabel.textAlignment = NSTextAlignmentCenter;
        _imageHintLabel.hidden = YES;
        [self.contentView addSubview:_imageHintLabel];

        _appCardView = [[UIView alloc] init];
        _appCardView.backgroundColor = [UIColor clearColor];
        _appCardView.userInteractionEnabled = NO;
        _appCardView.hidden = YES;
        [self.contentView addSubview:_appCardView];

        _appIconLabel = [[UILabel alloc] init];
        _appIconLabel.backgroundColor = ZCPrimaryBlueColor();
        _appIconLabel.textColor = [UIColor whiteColor];
        _appIconLabel.font = [UIFont boldSystemFontOfSize:22.0];
        _appIconLabel.textAlignment = NSTextAlignmentCenter;
        _appIconLabel.layer.cornerRadius = 10.0;
        _appIconLabel.layer.masksToBounds = YES;
        [_appCardView addSubview:_appIconLabel];

        _appIconImageView = [[UIImageView alloc] init];
        _appIconImageView.contentMode = UIViewContentModeScaleAspectFill;
        _appIconImageView.layer.cornerRadius = 10.0;
        _appIconImageView.layer.masksToBounds = YES;
        _appIconImageView.hidden = YES;
        [_appCardView addSubview:_appIconImageView];

        _appNameLabel = [[UILabel alloc] init];
        _appNameLabel.backgroundColor = [UIColor clearColor];
        _appNameLabel.font = [UIFont boldSystemFontOfSize:15.0];
        _appNameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_appCardView addSubview:_appNameLabel];

        _appSubtitleLabel = [[UILabel alloc] init];
        _appSubtitleLabel.backgroundColor = [UIColor clearColor];
        _appSubtitleLabel.font = [UIFont systemFontOfSize:11.0];
        _appSubtitleLabel.text = @"AppDoge · 点击查看与下载";
        _appSubtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_appCardView addSubview:_appSubtitleLabel];

        // 语音气泡内容：播放/停止符号 + 声波条 + 时长
        _voiceView = [[UIView alloc] init];
        _voiceView.backgroundColor = [UIColor clearColor];
        _voiceView.userInteractionEnabled = NO;
        _voiceView.hidden = YES;
        [self.contentView addSubview:_voiceView];

        _voicePlayLabel = [[UILabel alloc] init];
        _voicePlayLabel.backgroundColor = [UIColor clearColor];
        _voicePlayLabel.font = [UIFont systemFontOfSize:14.0];
        _voicePlayLabel.textAlignment = NSTextAlignmentCenter;
        _voicePlayLabel.text = @"▶";
        [_voiceView addSubview:_voicePlayLabel];

        _voiceBarsLabel = [[UILabel alloc] init];
        _voiceBarsLabel.backgroundColor = [UIColor clearColor];
        _voiceBarsLabel.font = [UIFont systemFontOfSize:12.0];
        _voiceBarsLabel.textAlignment = NSTextAlignmentCenter;
        [_voiceView addSubview:_voiceBarsLabel];

        _voiceDurationLabel = [[UILabel alloc] init];
        _voiceDurationLabel.backgroundColor = [UIColor clearColor];
        _voiceDurationLabel.font = [UIFont systemFontOfSize:12.0];
        _voiceDurationLabel.textAlignment = NSTextAlignmentRight;
        [_voiceView addSubview:_voiceDurationLabel];

        _timeLabel = [[UILabel alloc] init];
        _timeLabel.backgroundColor = [UIColor clearColor];
        _timeLabel.font = [UIFont systemFontOfSize:10.0];
        _timeLabel.textColor = ZCMutedTextColor();
        [self.contentView addSubview:_timeLabel];

        UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
        longPress.minimumPressDuration = 0.5;
        [self.contentView addGestureRecognizer:longPress];

        // 头像独立长按（群聊 @）
        _avatarLabel.userInteractionEnabled = YES;
        _avatarImageView.userInteractionEnabled = YES;
        for (UIView *avatar in @[_avatarLabel, _avatarImageView]) {
            UILongPressGestureRecognizer *avatarPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleAvatarLongPress:)];
            avatarPress.minimumPressDuration = 0.5;
            [avatar addGestureRecognizer:avatarPress];
        }
    }
    return self;
}

- (void)handleAvatarLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    if ([self.actionDelegate respondsToSelector:@selector(messageCellDidLongPressAvatar:)]) {
        [self.actionDelegate messageCellDidLongPressAvatar:self];
    }
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) {
        return;
    }
    if ([self.actionDelegate respondsToSelector:@selector(messageCellDidLongPress:)]) {
        [self.actionDelegate messageCellDidLongPress:self];
    }
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.currentImageContent = nil;
    self.hasCachedLayout = NO;
    self.voicePlaybackState = 0;
    [self.voiceBarsLabel.layer removeAnimationForKey:@"zchat.voicePulse"];
    self.voiceBarsLabel.alpha = 1.0;
    self.avatarImageView.alpha = 1.0;
    self.messageImageView.alpha = 1.0;
    self.voiceView.hidden = YES;
    self.messageImageView.image = nil;
    [self.imageSpinner stopAnimating];
    self.imageSpinner.hidden = YES;
    self.imageHintLabel.hidden = YES;
    self.currentAvatarPath = nil;
    self.avatarImageView.image = nil;
    self.avatarImageView.hidden = YES;
    self.avatarLabel.hidden = NO;
}

+ (CGFloat)cellHeightForMessage:(ZCMessage *)message
                          width:(CGFloat)width
                       outgoing:(BOOL)outgoing
                        isGroup:(BOOL)isGroup {
    ZCMessageLayout layout = ZCComputeMessageLayoutForMessage(message, outgoing, isGroup, width);
    return layout.cellHeight;
}

- (void)applyVoicePlaybackStateLabels {
    if (self.voicePlaybackState == 2) {
        self.voicePlayLabel.text = @"■";
    } else if (self.voicePlaybackState == 1) {
        self.voicePlayLabel.text = @"…";
    } else {
        self.voicePlayLabel.text = @"▶";
    }
}

- (void)updateVoiceBarsAnimation {
    UIView *bars = self.voiceBarsLabel;
    [bars.layer removeAnimationForKey:@"zchat.voicePulse"];
    bars.alpha = 1.0;
    if (self.voicePlaybackState != 2 || self.voiceView.hidden) {
        return;
    }
    // 播放中：声波条做轻微呼吸，提示正在出声
    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
    pulse.fromValue = @1.0;
    pulse.toValue = @0.35;
    pulse.duration = 0.45;
    pulse.autoreverses = YES;
    pulse.repeatCount = HUGE_VALF;
    pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [bars.layer addAnimation:pulse forKey:@"zchat.voicePulse"];
}

- (void)configureVoiceContentWithMessage:(ZCMessage *)message outgoing:(BOOL)outgoing {
    NSDictionary *info = ZCParseVoiceContent(message.text);
    NSString *url = info[@"url"];
    UIColor *voiceColor = (outgoing || ZCQQIsNightSkin()) ? [UIColor whiteColor] : ZCTextColor();
    self.voicePlayLabel.textColor = voiceColor;
    self.voiceDurationLabel.textColor = voiceColor;
    self.voiceBarsLabel.textColor = outgoing ? [UIColor colorWithWhite:1.0 alpha:0.85] : ZCMutedTextColor();
    self.voicePlaybackState = 0;
    [self updateVoiceBarsAnimation];
    if (url.length == 0) {
        self.voicePlayLabel.text = @"!";
        self.voiceBarsLabel.text = @"语音不可用";
        self.voiceDurationLabel.text = @"";
        return;
    }
    NSInteger duration = [info[@"duration"] integerValue];
    if (duration < 1) duration = 1;
    self.voiceBarsLabel.text = @"▂▄▆▇▆▄▂";
    self.voiceDurationLabel.text = [NSString stringWithFormat:@"%ld″", (long)duration];
    [self applyVoicePlaybackStateLabels];
}

- (void)updateVoicePlaybackState:(NSInteger)state {
    self.voicePlaybackState = state;
    if (!self.voiceView.hidden) {
        [self applyVoicePlaybackStateLabels];
        [self updateVoiceBarsAnimation];
    }
}

- (void)configureWithMessage:(ZCMessage *)message
                    outgoing:(BOOL)outgoing
                     isGroup:(BOOL)isGroup
                  avatarPath:(NSString *)avatarPath
                  avatarName:(NSString *)avatarName {
    self.message = message;
    self.outgoing = outgoing;
    self.isGroup = isGroup;
    self.hasCachedLayout = NO;
    self.bubbleView.outgoing = outgoing;
    self.bubbleView.recalled = message.recalled;
    self.senderLabel.textColor = ZCMutedTextColor();
    self.imageHintLabel.textColor = ZCMutedTextColor();
    self.messageImageView.backgroundColor = ZCIsDarkModeEnabled() ? ZCColorFromHex(0x3A3A3C) : ZCColorFromHex(0xEBEBEB);

    NSString *name = avatarName.length > 0 ? avatarName : (message.senderName.length > 0 ? message.senderName : (outgoing ? @"我" : @"?"));
    NSString *trimmedAvatar = [avatarPath stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    self.currentAvatarPath = trimmedAvatar ?: @"";
    self.avatarLabel.text = ZCInitialForName(name);
    self.avatarLabel.backgroundColor = ZCAvatarColorForName(name);
    self.avatarLabel.hidden = NO;
    self.avatarImageView.image = nil;
    self.avatarImageView.hidden = YES;
    if (trimmedAvatar.length > 0) {
        UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:trimmedAvatar maxPixelSize:ZCAvatarSide * 2.0];
        if (cached) {
            self.avatarImageView.alpha = 1.0;
            self.avatarImageView.image = cached;
            self.avatarImageView.hidden = NO;
            self.avatarLabel.hidden = YES;
        } else {
            ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
            [[ZCImageLoader sharedLoader] loadImageForContent:trimmedAvatar maxPixelSize:ZCAvatarSide * 2.0 completion:^(UIImage *image) {
                ZCMessageCell *strongSelf = [weakSelf object];
                if (!strongSelf || ![strongSelf.currentAvatarPath isEqualToString:trimmedAvatar]) {
                    return;
                }
                if (image) {
                    strongSelf.avatarImageView.alpha = 0.0;
                    strongSelf.avatarImageView.image = image;
                    strongSelf.avatarImageView.hidden = NO;
                    strongSelf.avatarLabel.hidden = YES;
                    [UIView animateWithDuration:0.18
                                          delay:0.0
                                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                                     animations:^{
                                         strongSelf.avatarImageView.alpha = 1.0;
                                     }
                                     completion:nil];
                }
            }];
        }
    }

    BOOL isImage = !message.recalled && [message.msgType isEqualToString:@"image"];
    BOOL isAppCard = !message.recalled && ZCAppDogeAppURLString(message.text, message.msgType).length > 0;
    NSDictionary *juboCard = message.recalled ? nil : ZCJuboCardDictionary(message.text);
    BOOL isJuboCard = juboCard != nil;
    NSDictionary *miniCard = message.recalled ? nil : ZCMiniAppCardDictionary(message.text);
    BOOL isMiniCard = miniCard != nil;
    NSDictionary *inviteCard = message.recalled ? nil : ZCGroupInviteCardDictionary(message.text);
    BOOL isInviteCard = inviteCard != nil;
    NSDictionary *delChatCard = message.recalled ? nil : ZCChatDeleteCardDictionary(message.text);
    BOOL isDelChatCard = delChatCard != nil;
    BOOL showCard = isAppCard || isJuboCard || isMiniCard || isInviteCard || isDelChatCard;
    BOOL isVoice = !message.recalled && !isImage && !showCard && ZCIsVoiceMessage(message.msgType, message.text);
    self.appCardView.hidden = !showCard;
    if (isInviteCard) {
        NSString *invName = ZCStringValue(inviteCard[@"name"]);
        NSString *invAvatar = ZCStringValue(inviteCard[@"avatar"]);
        NSString *fromName = ZCStringValue(inviteCard[@"from_name"]);
        self.appIconLabel.backgroundColor = ZCColorFromHex(0x576B95);
        self.appIconLabel.text = ZCInitialForName(invName.length > 0 ? invName : @"群");
        self.appNameLabel.text = invName.length > 0 ? invName : @"群聊";
        self.appNameLabel.textColor = outgoing ? [UIColor whiteColor] : ZCTextColor();
        self.appSubtitleLabel.text = fromName.length > 0 ? [NSString stringWithFormat:@"%@ 邀请你加入群聊", fromName] : @"邀请你加入群聊";
        self.appSubtitleLabel.textColor = outgoing ? [UIColor colorWithWhite:1.0 alpha:0.82] : ZCMutedTextColor();
        self.appIconImageView.image = nil;
        self.appIconImageView.hidden = YES;
        self.appIconLabel.hidden = NO;
        NSString *requestKey = [NSString stringWithFormat:@"invite:%@:%@", message.messageID ?: @"", invAvatar ?: @""];
        self.currentAppIconPath = requestKey;
        if (invAvatar.length > 0) {
            ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
            [[ZCImageLoader sharedLoader] loadImageForContent:invAvatar maxPixelSize:96.0 completion:^(UIImage *image) {
                ZCMessageCell *strongSelf = [weakSelf object];
                if (!strongSelf || ![strongSelf.currentAppIconPath isEqualToString:requestKey] || !image) return;
                strongSelf.appIconImageView.image = image;
                strongSelf.appIconImageView.hidden = NO;
                strongSelf.appIconLabel.hidden = YES;
            }];
        }
    } else if (isJuboCard) {
        NSString *preview = ZCJuboExcerpt(juboCard[@"preview"], 40);
        self.appIconLabel.backgroundColor = [UIColor colorWithRed:0.95 green:0.55 blue:0.18 alpha:1.0];
        self.appIconLabel.text = @"博";
        self.appNameLabel.text = preview.length > 0 ? preview : @"分享了一条巨博";
        self.appNameLabel.textColor = outgoing ? [UIColor whiteColor] : ZCTextColor();
        self.appSubtitleLabel.text = @"巨博 · 点击查看详情";
        self.appSubtitleLabel.textColor = outgoing ? [UIColor colorWithWhite:1.0 alpha:0.82] : ZCMutedTextColor();
        self.appIconImageView.image = nil;
        self.appIconImageView.hidden = YES;
        self.appIconLabel.hidden = NO;
        NSString *avatar = ZCStringValue(juboCard[@"avatar"]);
        NSString *requestKey = [NSString stringWithFormat:@"jubo:%@:%@", message.messageID ?: @"", avatar ?: @""];
        self.currentAppIconPath = requestKey;
        if (avatar.length > 0) {
            ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
            [[ZCImageLoader sharedLoader] loadImageForContent:avatar maxPixelSize:96.0 completion:^(UIImage *image) {
                ZCMessageCell *strongSelf = [weakSelf object];
                if (!strongSelf || ![strongSelf.currentAppIconPath isEqualToString:requestKey] || !image) return;
                strongSelf.appIconImageView.image = image;
                strongSelf.appIconImageView.hidden = NO;
                strongSelf.appIconLabel.hidden = YES;
            }];
        }
    } else if (isMiniCard) {
        NSString *miniName = ZCStringValue(miniCard[@"name"]);
        NSString *miniLogo = ZCStringValue(miniCard[@"logo"]);
        BOOL isGame = [ZCStringValue(miniCard[@"kind"]) isEqualToString:@"game"];
        self.appIconLabel.backgroundColor = ZCOnlineGreenColor();
        self.appIconLabel.text = ZCInitialForName(miniName.length > 0 ? miniName : @"小程序");
        self.appNameLabel.text = miniName.length > 0 ? miniName : @"小程序";
        self.appNameLabel.textColor = outgoing ? [UIColor whiteColor] : ZCTextColor();
        self.appSubtitleLabel.text = isGame ? @"ZChat 小游戏 · 点击打开" : @"ZChat 小程序 · 点击打开";
        self.appSubtitleLabel.textColor = outgoing ? [UIColor colorWithWhite:1.0 alpha:0.82] : ZCMutedTextColor();
        self.appIconImageView.image = nil;
        self.appIconImageView.hidden = YES;
        self.appIconLabel.hidden = NO;
        NSString *requestKey = [NSString stringWithFormat:@"mini:%@:%@", message.messageID ?: @"", miniLogo ?: @""];
        self.currentAppIconPath = requestKey;
        if (miniLogo.length > 0) {
            ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
            [[ZCImageLoader sharedLoader] loadImageForContent:miniLogo maxPixelSize:96.0 completion:^(UIImage *image) {
                ZCMessageCell *strongSelf = [weakSelf object];
                if (!strongSelf || ![strongSelf.currentAppIconPath isEqualToString:requestKey] || !image) return;
                strongSelf.appIconImageView.image = image;
                strongSelf.appIconImageView.hidden = NO;
                strongSelf.appIconLabel.hidden = YES;
            }];
        }
    } else if (isDelChatCard) {
        NSString *state = delChatCard[@"state"];
        NSString *toID = delChatCard[@"to"];
        id<ZCChatService> service = [ZCChatClient sharedClient].service;
        BOOL isReceiver = [toID length] > 0 && [toID isEqualToString:service.currentUserID];
        NSString *meta = @"等待对方确认";
        if ([state isEqualToString:@"done"]) meta = @"双方的聊天记录已全部删除";
        else if ([state isEqualToString:@"refused"]) meta = @"对方拒绝了删除请求";
        else if ([state isEqualToString:@"canceled"]) meta = @"请求已取消";
        else meta = isReceiver ? @"对方请求删除全部聊天记录 · 点击处理" : @"需对方同意后才会删除";
        self.appIconLabel.backgroundColor = ZCWarningRedColor();
        self.appIconLabel.text = @"删";
        self.appNameLabel.text = @"删除聊天记录";
        self.appNameLabel.textColor = outgoing ? [UIColor whiteColor] : ZCTextColor();
        self.appSubtitleLabel.text = meta;
        self.appSubtitleLabel.textColor = outgoing ? [UIColor colorWithWhite:1.0 alpha:0.82] : ZCMutedTextColor();
        self.appIconImageView.image = nil;
        self.appIconImageView.hidden = YES;
        self.appIconLabel.hidden = NO;
        self.currentAppIconPath = nil;
    } else if (isAppCard) {
        NSString *appName = ZCAppDogeAppName(message.text, message.msgType);
        self.appIconLabel.backgroundColor = ZCPrimaryBlueColor();
        self.appSubtitleLabel.text = @"AppDoge · 点击查看与下载";
        self.appIconLabel.text = ZCInitialForName(appName);
        self.appNameLabel.text = appName;
        self.appNameLabel.textColor = outgoing ? [UIColor whiteColor] : ZCTextColor();
        self.appSubtitleLabel.textColor = outgoing ? [UIColor colorWithWhite:1.0 alpha:0.82] : ZCMutedTextColor();
        self.appIconImageView.image = nil;
        self.appIconImageView.hidden = YES;
        self.appIconLabel.hidden = NO;
        NSString *requestKey = [NSString stringWithFormat:@"%@:%@", message.messageID ?: @"", message.text ?: @""];
        self.currentAppIconPath = requestKey;
        ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
        [ZCAppDogeIconLoader iconURLStringForText:message.text msgType:message.msgType completion:^(NSString *iconURLString) {
            ZCMessageCell *strongSelf = [weakSelf object];
            if (!strongSelf || iconURLString.length == 0 || ![strongSelf.currentAppIconPath isEqualToString:requestKey]) return;
            strongSelf.currentAppIconPath = iconURLString;
            [[ZCImageLoader sharedLoader] loadImageForContent:iconURLString maxPixelSize:96.0 completion:^(UIImage *image) {
                ZCMessageCell *innerSelf = [weakSelf object];
                if (!innerSelf || ![innerSelf.currentAppIconPath isEqualToString:iconURLString] || !image) return;
                innerSelf.appIconImageView.image = image;
                innerSelf.appIconImageView.hidden = NO;
                innerSelf.appIconLabel.hidden = YES;
            }];
        }];
    } else {
        self.currentAppIconPath = nil;
        self.appIconImageView.image = nil;
        self.appIconImageView.hidden = YES;
        self.appIconLabel.hidden = NO;
    }
    if (isGroup && !outgoing) {
        self.senderLabel.hidden = NO;
        self.senderLabel.text = message.senderName.length > 0 ? message.senderName : @"群成员";
    } else {
        self.senderLabel.hidden = YES;
        self.senderLabel.text = @"";
    }

    self.messageLabel.hidden = isImage || showCard || isVoice;
    self.messageImageView.hidden = !isImage;
    self.imageFrameView.hidden = !isImage;
    self.bubbleView.imageBubble = isImage;
    self.voiceView.hidden = !isVoice;
    if (isImage) {
        self.messageLabel.text = @"";
        NSString *content = message.text ?: @"";
        self.currentImageContent = content;
        UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:content maxPixelSize:ZCImageBubbleSide];
        if (cached) {
            self.messageImageView.alpha = 1.0;
            self.messageImageView.image = cached;
            [self.imageSpinner stopAnimating];
            self.imageSpinner.hidden = YES;
            self.imageHintLabel.hidden = YES;
        } else {
            self.messageImageView.alpha = 1.0;
            self.messageImageView.image = nil;
            self.imageHintLabel.hidden = YES;
            self.imageHintLabel.text = @"";
            if (content.length == 0) {
                self.imageSpinner.hidden = YES;
                [self.imageSpinner stopAnimating];
                self.imageHintLabel.text = @"图片不可用";
                self.imageHintLabel.hidden = NO;
            } else {
                self.imageSpinner.hidden = NO;
                [self.imageSpinner startAnimating];
                ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
                [[ZCImageLoader sharedLoader] loadImageForContent:content maxPixelSize:ZCImageBubbleSide completion:^(UIImage *image) {
                    ZCMessageCell *strongSelf = [weakSelf object];
                    if (!strongSelf || ![strongSelf.currentImageContent isEqualToString:content]) {
                        return;
                    }
                    [strongSelf.imageSpinner stopAnimating];
                    strongSelf.imageSpinner.hidden = YES;
                    if (image) {
                        strongSelf.messageImageView.alpha = 0.0;
                        strongSelf.messageImageView.image = image;
                        strongSelf.imageHintLabel.hidden = YES;
                        [UIView animateWithDuration:0.22
                                              delay:0.0
                                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                                         animations:^{
                                             strongSelf.messageImageView.alpha = 1.0;
                                         }
                                         completion:nil];
                    } else {
                        strongSelf.imageHintLabel.text = @"图片加载失败";
                        strongSelf.imageHintLabel.hidden = NO;
                    }
                }];
            }
        }
    } else if (isVoice) {
        self.currentImageContent = nil;
        self.messageImageView.image = nil;
        [self.imageSpinner stopAnimating];
        self.imageSpinner.hidden = YES;
        self.imageHintLabel.hidden = YES;
        self.messageLabel.text = @"";
        [self configureVoiceContentWithMessage:message outgoing:outgoing];
    } else {
        self.currentImageContent = nil;
        self.messageImageView.image = nil;
        [self.imageSpinner stopAnimating];
        self.imageSpinner.hidden = YES;
        self.imageHintLabel.hidden = YES;
        self.messageLabel.text = [message displayText];
        self.messageLabel.font = [message.msgType isEqualToString:@"emoji"] && !message.recalled ? [UIFont systemFontOfSize:24.0] : [UIFont boldSystemFontOfSize:15.0];
        if (message.recalled) {
            self.messageLabel.textColor = ZCMutedTextColor();
        } else {
            self.messageLabel.textColor = (outgoing || ZCQQIsNightSkin()) ? [UIColor colorWithWhite:0.96 alpha:1.0] : ZCTextColor();
        }
    }

    if (message.pending) {
        self.timeLabel.text = @"发送中…";
        self.timeLabel.textColor = ZCMutedTextColor();
    } else if (message.failed) {
        self.timeLabel.text = @"发送失败";
        self.timeLabel.textColor = ZCWarningRedColor();
    } else {
        self.timeLabel.text = ZCChatTimeString(message.createdAt);
        self.timeLabel.textColor = ZCMutedTextColor();
    }
    self.timeLabel.textAlignment = outgoing ? NSTextAlignmentRight : NSTextAlignmentLeft;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width;
    if (width <= 0) {
        width = self.bounds.size.width;
    }
    if (!self.message) {
        return;
    }
    ZCMessageLayout layout;
    if (self.hasCachedLayout && fabs(width - self.cachedLayoutWidth) < 0.5) {
        layout = self.cachedLayout;
    } else {
        layout = ZCComputeMessageLayoutForMessage(self.message, self.outgoing, self.isGroup, width);
        self.cachedLayout = layout;
        self.cachedLayoutWidth = width;
        self.hasCachedLayout = YES;
    }
    self.avatarLabel.frame = layout.avatarFrame;
    self.avatarImageView.frame = layout.avatarFrame;
    self.bubbleView.frame = layout.bubbleFrame;
    self.imageFrameView.frame = layout.isImage ? CGRectInset(layout.contentFrame, -5.0, -5.0) : CGRectZero;
    self.senderLabel.frame = layout.senderFrame;
    self.timeLabel.frame = layout.timeFrame;
    self.appCardView.frame = layout.isAppCard ? layout.contentFrame : CGRectZero;
    self.voiceView.frame = layout.isVoice ? layout.contentFrame : CGRectZero;
    if (layout.isAppCard) {
        self.messageLabel.frame = CGRectZero;
        self.messageImageView.frame = CGRectZero;
        self.imageSpinner.center = CGPointZero;
        self.imageHintLabel.frame = CGRectZero;
        self.appIconLabel.frame = CGRectMake(0.0, 2.0, 48.0, 48.0);
        self.appIconImageView.frame = self.appIconLabel.frame;
        self.appNameLabel.frame = CGRectMake(58.0, 4.0, MAX(20.0, layout.contentFrame.size.width - 58.0), 22.0);
        self.appSubtitleLabel.frame = CGRectMake(58.0, 29.0, MAX(20.0, layout.contentFrame.size.width - 58.0), 16.0);
    } else if (layout.isImage) {
        self.messageLabel.frame = CGRectZero;
        self.messageImageView.frame = layout.contentFrame;
        self.imageSpinner.center = CGPointMake(CGRectGetMidX(layout.contentFrame), CGRectGetMidY(layout.contentFrame));
        self.imageHintLabel.frame = CGRectMake(CGRectGetMinX(layout.contentFrame) + 6.0,
                                               CGRectGetMidY(layout.contentFrame) - 9.0,
                                               CGRectGetWidth(layout.contentFrame) - 12.0,
                                               18.0);
    } else if (layout.isVoice) {
        self.messageLabel.frame = CGRectZero;
        self.messageImageView.frame = CGRectZero;
        self.imageSpinner.center = CGPointZero;
        self.imageHintLabel.frame = CGRectZero;
        CGFloat voiceWidth = layout.contentFrame.size.width;
        CGFloat voiceHeight = layout.contentFrame.size.height;
        self.voicePlayLabel.frame = CGRectMake(0.0, 0.0, 24.0, voiceHeight);
        self.voiceDurationLabel.frame = CGRectMake(MAX(24.0, voiceWidth - 32.0), 0.0, 32.0, voiceHeight);
        self.voiceBarsLabel.frame = CGRectMake(26.0, 0.0, MAX(10.0, voiceWidth - 26.0 - 34.0), voiceHeight);
    } else {
        self.messageLabel.frame = layout.contentFrame;
        self.messageImageView.frame = CGRectZero;
        self.imageSpinner.center = CGPointZero;
        self.imageHintLabel.frame = CGRectZero;
    }
}

@end
