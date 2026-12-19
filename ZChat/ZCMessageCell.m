#import "ZCMessageCell.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCImageLoader.h"

static const CGFloat ZCImageBubbleSide = 150.0;

typedef struct {
    CGRect bubbleFrame;
    CGRect contentFrame;
    CGRect senderFrame;
    CGRect timeFrame;
    CGFloat cellHeight;
    BOOL isImage;
} ZCMessageLayout;

static ZCMessageLayout ZCComputeMessageLayoutForMessage(ZCMessage *message, BOOL outgoing, BOOL isGroup, CGFloat cellWidth) {
    ZCMessageLayout layout;
    memset(&layout, 0, sizeof(layout));
    if (cellWidth <= 0) {
        cellWidth = 320.0;
    }
    BOOL recalled = message.recalled;
    BOOL image = !recalled && [message.msgType isEqualToString:@"image"];
    CGFloat margin = 10.0;
    CGFloat senderHeight = (isGroup && !outgoing) ? 15.0 : 0.0;
    CGFloat top = 4.0 + senderHeight;
    CGFloat maxBubbleWidth = floor(cellWidth * 0.72);

    CGFloat bubbleWidth = 0.0;
    CGFloat bubbleHeight = 0.0;
    CGRect contentFrame = CGRectZero;
    if (image) {
        bubbleWidth = ZCImageBubbleSide + 8.0;
        bubbleHeight = ZCImageBubbleSide + 8.0;
        CGFloat bubbleX = outgoing ? (cellWidth - margin - bubbleWidth) : margin;
        contentFrame = CGRectMake(bubbleX + 4.0, top + 4.0, ZCImageBubbleSide, ZCImageBubbleSide);
    } else {
        UIFont *font = [UIFont systemFontOfSize:15.0];
        CGFloat maxTextWidth = MAX(40.0, maxBubbleWidth - 20.0);
        NSString *text = [message displayText];
        if (text.length == 0) {
            text = @" ";
        }
        CGSize textSize = [text sizeWithFont:font
                           constrainedToSize:CGSizeMake(maxTextWidth, CGFLOAT_MAX)
                               lineBreakMode:NSLineBreakByWordWrapping];
        CGFloat textWidth = MIN(maxTextWidth, MAX(1.0, ceil(textSize.width)));
        CGFloat textHeight = MAX(15.0, ceil(textSize.height));
        bubbleWidth = textWidth + 20.0;
        bubbleHeight = textHeight + 16.0;
        CGFloat bubbleX = outgoing ? (cellWidth - margin - bubbleWidth) : margin;
        contentFrame = CGRectMake(bubbleX + 10.0, top + 8.0, textWidth, textHeight);
    }
    CGFloat bubbleX = outgoing ? (cellWidth - margin - bubbleWidth) : margin;
    layout.bubbleFrame = CGRectMake(bubbleX, top, bubbleWidth, bubbleHeight);
    layout.contentFrame = contentFrame;
    layout.senderFrame = CGRectMake(margin, 3.0, cellWidth - 2.0 * margin, 13.0);
    layout.timeFrame = CGRectMake(margin, top + bubbleHeight + 3.0, cellWidth - 2.0 * margin, 12.0);
    layout.cellHeight = CGRectGetMaxY(layout.timeFrame) + 6.0;
    layout.isImage = image;
    return layout;
}

@interface ZCBubbleView : UIView
@property (nonatomic, assign) BOOL outgoing;
@property (nonatomic, assign) BOOL recalled;
@end

@implementation ZCBubbleView

- (void)setOutgoing:(BOOL)outgoing {
    _outgoing = outgoing;
    [self setNeedsDisplay];
}

- (void)setRecalled:(BOOL)recalled {
    _recalled = recalled;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, 0.25, 0.25) cornerRadius:12.0];
    if (self.recalled) {
        [[ZCColorFromHex(0xE2E5EA) colorWithAlphaComponent:0.95] setFill];
        [path fill];
        return;
    }
    if (self.outgoing) {
        [ZCPrimaryBlueColor() setFill];
        [path fill];
    } else {
        [[UIColor whiteColor] setFill];
        [path fill];
        [ZCColorFromHex(0xD9DDE4) setStroke];
        path.lineWidth = 0.5;
        [path stroke];
    }
}

@end

@interface ZCMessageCell ()
@property (nonatomic, strong) ZCBubbleView *bubbleView;
@property (nonatomic, strong) UILabel *messageLabel;
@property (nonatomic, strong) UILabel *senderLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIImageView *messageImageView;
@property (nonatomic, strong) UIActivityIndicatorView *imageSpinner;
@property (nonatomic, strong) UILabel *imageHintLabel;
@property (nonatomic, strong) ZCMessage *message;
@property (nonatomic, copy) NSString *currentImageContent;
@property (nonatomic, assign) BOOL outgoing;
@property (nonatomic, assign) BOOL isGroup;
@end

@implementation ZCMessageCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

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
        _messageImageView.layer.cornerRadius = 9.0;
        _messageImageView.layer.masksToBounds = YES;
        _messageImageView.userInteractionEnabled = NO;
        _messageImageView.hidden = YES;
        [self.contentView addSubview:_messageImageView];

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

        _timeLabel = [[UILabel alloc] init];
        _timeLabel.backgroundColor = [UIColor clearColor];
        _timeLabel.font = [UIFont systemFontOfSize:10.0];
        _timeLabel.textColor = ZCMutedTextColor();
        [self.contentView addSubview:_timeLabel];
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.currentImageContent = nil;
    self.messageImageView.image = nil;
    [self.imageSpinner stopAnimating];
    self.imageSpinner.hidden = YES;
    self.imageHintLabel.hidden = YES;
}

+ (CGFloat)cellHeightForMessage:(ZCMessage *)message
                          width:(CGFloat)width
                       outgoing:(BOOL)outgoing
                        isGroup:(BOOL)isGroup {
    ZCMessageLayout layout = ZCComputeMessageLayoutForMessage(message, outgoing, isGroup, width);
    return layout.cellHeight;
}

- (void)configureWithMessage:(ZCMessage *)message outgoing:(BOOL)outgoing isGroup:(BOOL)isGroup {
    self.message = message;
    self.outgoing = outgoing;
    self.isGroup = isGroup;
    self.bubbleView.outgoing = outgoing;
    self.bubbleView.recalled = message.recalled;

    BOOL isImage = !message.recalled && [message.msgType isEqualToString:@"image"];
    if (isGroup && !outgoing) {
        self.senderLabel.hidden = NO;
        self.senderLabel.text = message.senderName.length > 0 ? message.senderName : @"群成员";
    } else {
        self.senderLabel.hidden = YES;
        self.senderLabel.text = @"";
    }

    self.messageLabel.hidden = isImage;
    self.messageImageView.hidden = !isImage;
    if (isImage) {
        self.messageLabel.text = @"";
        NSString *content = message.text ?: @"";
        self.currentImageContent = content;
        UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:content maxPixelSize:ZCImageBubbleSide];
        if (cached) {
            self.messageImageView.image = cached;
            [self.imageSpinner stopAnimating];
            self.imageSpinner.hidden = YES;
            self.imageHintLabel.hidden = YES;
        } else {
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
                __weak ZCMessageCell *weakSelf = self;
                [[ZCImageLoader sharedLoader] loadImageForContent:content maxPixelSize:ZCImageBubbleSide completion:^(UIImage *image) {
                    ZCMessageCell *strongSelf = weakSelf;
                    if (!strongSelf || ![strongSelf.currentImageContent isEqualToString:content]) {
                        return;
                    }
                    [strongSelf.imageSpinner stopAnimating];
                    strongSelf.imageSpinner.hidden = YES;
                    if (image) {
                        strongSelf.messageImageView.image = image;
                        strongSelf.imageHintLabel.hidden = YES;
                    } else {
                        strongSelf.imageHintLabel.text = @"图片加载失败";
                        strongSelf.imageHintLabel.hidden = NO;
                    }
                }];
            }
        }
    } else {
        self.currentImageContent = nil;
        self.messageImageView.image = nil;
        [self.imageSpinner stopAnimating];
        self.imageSpinner.hidden = YES;
        self.imageHintLabel.hidden = YES;
        self.messageLabel.text = [message displayText];
        if (message.recalled) {
            self.messageLabel.textColor = ZCMutedTextColor();
        } else {
            self.messageLabel.textColor = outgoing ? [UIColor whiteColor] : ZCTextColor();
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
    ZCMessageLayout layout = ZCComputeMessageLayoutForMessage(self.message, self.outgoing, self.isGroup, width);
    self.bubbleView.frame = layout.bubbleFrame;
    self.senderLabel.frame = layout.senderFrame;
    self.timeLabel.frame = layout.timeFrame;
    if (layout.isImage) {
        self.messageLabel.frame = CGRectZero;
        self.messageImageView.frame = layout.contentFrame;
        self.imageSpinner.center = CGPointMake(CGRectGetMidX(layout.contentFrame), CGRectGetMidY(layout.contentFrame));
        self.imageHintLabel.frame = CGRectMake(CGRectGetMinX(layout.contentFrame) + 6.0,
                                               CGRectGetMidY(layout.contentFrame) - 9.0,
                                               CGRectGetWidth(layout.contentFrame) - 12.0,
                                               18.0);
    } else {
        self.messageLabel.frame = layout.contentFrame;
        self.messageImageView.frame = CGRectZero;
        self.imageSpinner.center = CGPointZero;
        self.imageHintLabel.frame = CGRectZero;
    }
}

@end
