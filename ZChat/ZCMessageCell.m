#import "ZCMessageCell.h"
#import "ZCUI.h"
#import "ZCUtil.h"

typedef struct {
    CGRect bubbleFrame;
    CGRect textFrame;
    CGRect timeFrame;
    CGFloat cellHeight;
} ZCMessageLayout;

static ZCMessageLayout ZCComputeMessageLayout(NSString *displayText, CGFloat cellWidth) {
    ZCMessageLayout layout;
    if (cellWidth <= 0) {
        cellWidth = 320.0;
    }
    UIFont *font = [UIFont systemFontOfSize:15.0];
    CGFloat margin = 10.0;
    CGFloat maxBubbleWidth = floor(cellWidth * 0.72);
    CGFloat maxTextWidth = MAX(40.0, maxBubbleWidth - 20.0);
    NSString *text = displayText.length > 0 ? displayText : @" ";
    CGSize textSize = [text sizeWithFont:font
                       constrainedToSize:CGSizeMake(maxTextWidth, CGFLOAT_MAX)
                           lineBreakMode:NSLineBreakByWordWrapping];
    CGFloat textWidth = MIN(maxTextWidth, MAX(1.0, ceil(textSize.width)));
    CGFloat textHeight = MAX(15.0, ceil(textSize.height));
    CGFloat bubbleWidth = textWidth + 20.0;
    CGFloat bubbleHeight = textHeight + 16.0;
    CGFloat bubbleX = margin;
    layout.bubbleFrame = CGRectMake(bubbleX, 4.0, bubbleWidth, bubbleHeight);
    layout.textFrame = CGRectMake(bubbleX + 10.0, 4.0 + 8.0, textWidth, textHeight);
    layout.timeFrame = CGRectMake(margin, 4.0 + bubbleHeight + 3.0, cellWidth - 2.0 * margin, 12.0);
    layout.cellHeight = CGRectGetMaxY(layout.timeFrame) + 6.0;
    return layout;
}

static ZCMessageLayout ZCComputeMessageLayoutForOutgoing(NSString *displayText, BOOL outgoing, CGFloat cellWidth) {
    ZCMessageLayout layout = ZCComputeMessageLayout(displayText, cellWidth);
    if (outgoing) {
        CGFloat bubbleWidth = layout.bubbleFrame.size.width;
        CGFloat newX = cellWidth - 10.0 - bubbleWidth;
        layout.bubbleFrame.origin.x = newX;
        layout.textFrame.origin.x = newX + 10.0;
    }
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
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, assign) BOOL outgoing;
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

        _messageLabel = [[UILabel alloc] init];
        _messageLabel.backgroundColor = [UIColor clearColor];
        _messageLabel.font = [UIFont systemFontOfSize:15.0];
        _messageLabel.numberOfLines = 0;
        _messageLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _messageLabel.userInteractionEnabled = NO;
        [self.contentView addSubview:_messageLabel];

        _timeLabel = [[UILabel alloc] init];
        _timeLabel.backgroundColor = [UIColor clearColor];
        _timeLabel.font = [UIFont systemFontOfSize:10.0];
        _timeLabel.textColor = ZCMutedTextColor();
        [self.contentView addSubview:_timeLabel];
    }
    return self;
}

+ (CGFloat)cellHeightForMessage:(ZCMessage *)message width:(CGFloat)width {
    ZCMessageLayout layout = ZCComputeMessageLayout([message displayText], width);
    return layout.cellHeight;
}

- (void)configureWithMessage:(ZCMessage *)message outgoing:(BOOL)outgoing {
    self.outgoing = outgoing;
    NSString *displayText = [message displayText];
    self.bubbleView.outgoing = outgoing;
    self.bubbleView.recalled = message.recalled;

    self.messageLabel.text = displayText;
    if (message.recalled) {
        self.messageLabel.textColor = ZCMutedTextColor();
    } else {
        self.messageLabel.textColor = outgoing ? [UIColor whiteColor] : ZCTextColor();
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
    ZCMessageLayout layout = ZCComputeMessageLayoutForOutgoing(self.messageLabel.text, self.outgoing, width);
    self.bubbleView.frame = layout.bubbleFrame;
    self.messageLabel.frame = layout.textFrame;
    self.timeLabel.frame = layout.timeFrame;
}

@end
