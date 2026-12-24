#import "ZCListCell.h"
#import "ZCUI.h"
#import "ZCUtil.h"
#import "ZCImageLoader.h"
#import "ZCQQTheme.h"

@interface ZCListCell ()
@property (nonatomic, strong) UILabel *chevronLabel;
@property (nonatomic, assign) BOOL showsAvatar;
@property (nonatomic, assign) BOOL showsSubtitle;
@property (nonatomic, assign) BOOL showsRight;
@property (nonatomic, assign) BOOL showsChevron;
@end

@implementation ZCListCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        ZCApplySkeuoCellAppearance(self);
        self.selectionStyle = UITableViewCellSelectionStyleGray;
        _titleLabel = [[UILabel alloc] init];
        _titleLabel.backgroundColor = [UIColor clearColor];
        _titleLabel.font = [UIFont systemFontOfSize:16.0];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.backgroundColor = [UIColor clearColor];
        _subtitleLabel.font = [UIFont systemFontOfSize:12.0];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_subtitleLabel];

        _rightLabel = [[UILabel alloc] init];
        _rightLabel.backgroundColor = [UIColor clearColor];
        _rightLabel.font = [UIFont systemFontOfSize:13.0];
        _rightLabel.textAlignment = NSTextAlignmentRight;
        _rightLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_rightLabel];

        _chevronLabel = [[UILabel alloc] init];
        _chevronLabel.backgroundColor = [UIColor clearColor];
        _chevronLabel.font = [UIFont boldSystemFontOfSize:18.0];
        _chevronLabel.textAlignment = NSTextAlignmentCenter;
        _chevronLabel.text = @"›";
        [self.contentView addSubview:_chevronLabel];

        _avatarLabel = [[UILabel alloc] init];
        _avatarLabel.backgroundColor = [UIColor whiteColor];
        _avatarLabel.textColor = [UIColor whiteColor];
        _avatarLabel.font = [UIFont boldSystemFontOfSize:15.0];
        _avatarLabel.textAlignment = NSTextAlignmentCenter;
        _avatarLabel.layer.cornerRadius = 20.0;
        _avatarLabel.layer.masksToBounds = YES;
        [self.contentView addSubview:_avatarLabel];

        _avatarImageView = [[UIImageView alloc] init];
        _avatarImageView.backgroundColor = [UIColor clearColor];
        _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarImageView.layer.cornerRadius = 20.0;
        _avatarImageView.layer.masksToBounds = YES;
        _avatarImageView.hidden = YES;
        [self.contentView addSubview:_avatarImageView];
    }
    return self;
}

- (void)configureWithTitle:(NSString *)title
                  subtitle:(NSString *)subtitle
                avatarPath:(NSString *)avatarPath
                avatarName:(NSString *)avatarName
                 rightText:(NSString *)rightText
                rightColor:(UIColor *)rightColor
               showChevron:(BOOL)showChevron
               destructive:(BOOL)destructive {
    ZCQQApplyCellAppearance(self);
    BOOL night = ZCQQIsNightSkin();
    UIColor *primaryText = night ? [UIColor colorWithWhite:0.94 alpha:1.0] : ZCTextColor();
    UIColor *secondaryText = night ? [UIColor colorWithWhite:0.70 alpha:1.0] : ZCMutedTextColor();
    self.titleLabel.textColor = destructive ? ZCWarningRedColor() : primaryText;
    self.subtitleLabel.textColor = secondaryText;
    self.rightLabel.textColor = night ? (rightText.length > 0 && rightColor != ZCMutedTextColor() ? rightColor : secondaryText) : (rightColor ?: ZCMutedTextColor());
    self.chevronLabel.textColor = secondaryText;

    self.titleLabel.text = title ?: @"";
    self.subtitleLabel.text = subtitle ?: @"";
    self.rightLabel.text = rightText ?: @"";
    self.showsSubtitle = (subtitle.length > 0);
    self.showsRight = (rightText.length > 0);
    self.showsChevron = showChevron;
    self.subtitleLabel.hidden = !self.showsSubtitle;
    self.rightLabel.hidden = !self.showsRight;
    self.chevronLabel.hidden = !showChevron;

    NSString *trimmed = [avatarPath stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    self.showsAvatar = (avatarPath != nil || avatarName != nil);
    self.currentAvatarPath = trimmed ?: @"";
    self.avatarImageView.image = nil;
    self.avatarImageView.hidden = YES;
    self.avatarLabel.hidden = YES;
    if (self.showsAvatar) {
        NSString *name = avatarName.length > 0 ? avatarName : (title.length > 0 ? title : @"?");
        self.avatarLabel.hidden = NO;
        self.avatarLabel.text = ZCInitialForName(name);
        self.avatarLabel.backgroundColor = ZCAvatarColorForName(name);
        if (trimmed.length > 0) {
            UIImage *cached = [[ZCImageLoader sharedLoader] cachedImageForContent:trimmed maxPixelSize:80.0];
            if (cached) {
                self.avatarImageView.image = cached;
                self.avatarImageView.hidden = NO;
                self.avatarLabel.hidden = YES;
            } else {
                ZCWeakReference *weakSelf = [ZCWeakReference referenceWithObject:self];
                [[ZCImageLoader sharedLoader] loadImageForContent:trimmed maxPixelSize:80.0 completion:^(UIImage *image) {
                    ZCListCell *strongSelf = [weakSelf object];
                    if (!strongSelf || ![strongSelf.currentAvatarPath isEqualToString:trimmed]) {
                        return;
                    }
                    if (image) {
                        strongSelf.avatarImageView.image = image;
                        strongSelf.avatarImageView.hidden = NO;
                        strongSelf.avatarLabel.hidden = YES;
                    }
                }];
            }
        }
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width;
    CGFloat height = self.contentView.bounds.size.height;
    if (width <= 0 || height <= 0) {
        return;
    }
    self.chevronLabel.frame = CGRectMake(width - 24.0, 0, 12.0, height);
    CGFloat chevronReserve = self.showsChevron ? 22.0 : 0.0;
    CGFloat rightEdge = width - 16.0 - chevronReserve;

    CGFloat textX = 16.0;
    if (self.showsAvatar) {
        CGRect avatarFrame = CGRectMake(12.0, (height - 40.0) / 2.0, 40.0, 40.0);
        self.avatarLabel.frame = avatarFrame;
        self.avatarImageView.frame = avatarFrame;
        textX = 62.0;
    } else {
        self.avatarLabel.frame = CGRectZero;
        self.avatarImageView.frame = CGRectZero;
    }

    CGFloat rightWidth = 0.0;
    if (self.showsRight) {
        CGSize measured = [self.rightLabel.text sizeWithFont:self.rightLabel.font];
        rightWidth = MIN(130.0, MAX(36.0, ceil(measured.width)));
        self.rightLabel.frame = CGRectMake(rightEdge - rightWidth, 0, rightWidth, height);
    } else {
        self.rightLabel.frame = CGRectZero;
    }
    CGFloat textWidth = MAX(20.0, rightEdge - rightWidth - textX - (self.showsRight ? 8.0 : 0.0));
    if (self.showsSubtitle) {
        self.titleLabel.frame = CGRectMake(textX, 8.0, textWidth, 22.0);
        self.subtitleLabel.frame = CGRectMake(textX, 29.0, textWidth, 18.0);
    } else {
        self.titleLabel.frame = CGRectMake(textX, 0, textWidth, height);
        self.subtitleLabel.frame = CGRectZero;
    }
}

@end
