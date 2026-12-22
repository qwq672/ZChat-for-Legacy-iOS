#import <UIKit/UIKit.h>
#import "ZCMessage.h"

@class ZCMessageCell;

@protocol ZCMessageCellActionDelegate <NSObject>
- (void)messageCellDidLongPress:(ZCMessageCell *)cell;
@optional
// 群聊里长按他人头像：@
- (void)messageCellDidLongPressAvatar:(ZCMessageCell *)cell;
@end

@interface ZCMessageCell : UITableViewCell

@property (nonatomic, assign) id<ZCMessageCellActionDelegate> actionDelegate;

+ (CGFloat)cellHeightForMessage:(ZCMessage *)message
                          width:(CGFloat)width
                       outgoing:(BOOL)outgoing
                        isGroup:(BOOL)isGroup;
- (void)configureWithMessage:(ZCMessage *)message
                    outgoing:(BOOL)outgoing
                     isGroup:(BOOL)isGroup
                  avatarPath:(NSString *)avatarPath
                  avatarName:(NSString *)avatarName;

// 语音气泡播放状态：0 空闲（▶）、1 加载中（…）、2 播放中（■）
- (void)updateVoicePlaybackState:(NSInteger)state;

@end
