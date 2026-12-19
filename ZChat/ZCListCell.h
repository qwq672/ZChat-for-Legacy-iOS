#import <UIKit/UIKit.h>

@interface ZCListCell : UITableViewCell
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *rightLabel;
@property (nonatomic, strong) UILabel *avatarLabel;
@property (nonatomic, strong) UIImageView *avatarImageView;
@property (nonatomic, copy) NSString *currentAvatarPath;

- (void)configureWithTitle:(NSString *)title
                  subtitle:(NSString *)subtitle
                avatarPath:(NSString *)avatarPath
                avatarName:(NSString *)avatarName
                 rightText:(NSString *)rightText
                rightColor:(UIColor *)rightColor
               showChevron:(BOOL)showChevron
               destructive:(BOOL)destructive;
@end
