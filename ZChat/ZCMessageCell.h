#import <UIKit/UIKit.h>
#import "ZCMessage.h"

@interface ZCMessageCell : UITableViewCell

+ (CGFloat)cellHeightForMessage:(ZCMessage *)message width:(CGFloat)width;
- (void)configureWithMessage:(ZCMessage *)message outgoing:(BOOL)outgoing;

@end
