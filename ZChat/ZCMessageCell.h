#import <UIKit/UIKit.h>
#import "ZCMessage.h"

@interface ZCMessageCell : UITableViewCell

+ (CGFloat)cellHeightForMessage:(ZCMessage *)message
                          width:(CGFloat)width
                       outgoing:(BOOL)outgoing
                        isGroup:(BOOL)isGroup;
- (void)configureWithMessage:(ZCMessage *)message
                    outgoing:(BOOL)outgoing
                     isGroup:(BOOL)isGroup
                  avatarPath:(NSString *)avatarPath
                  avatarName:(NSString *)avatarName;

@end
