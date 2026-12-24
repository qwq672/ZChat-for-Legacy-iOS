#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// QQ 专版皮肤（0 经典 Classic / 1 紫色花语 Purple / 2 怀旧纸张 OldPaper / 3 工业时代 Industry / 4 静谧深夜 Night）
NSInteger ZCQQCurrentSkin(void);
void ZCSetQQCurrentSkin(NSInteger skin);
NSString *ZCQQSkinName(NSInteger skin);
BOOL ZCQQIsNightSkin(void);

UIImage *ZCQQSkinBackgroundImage(void);
UIImage *ZCQQSkinBackgroundImageForIndex(NSInteger index);
UIImage *ZCQQSkinThumbImage(NSInteger index);
void ZCQQApplySkinBackgroundToTableView(UITableView *tableView);

// 已按气泡尾巴方向处理好的九宫格拉伸图（皮肤 4 使用 QQ 1.0「静谧深夜」暗色气泡）
UIImage *ZCQQBubbleImage(BOOL outgoing);
UIImage *ZCQQImageFrameImage(void);
unsigned int ZCQQNavigationBarBaseHex(void);

// 列表与分组头皮肤（对应原版 cell_bg / skin%i_buddyteam）
void ZCQQApplyCellAppearance(UITableViewCell *cell);
void ZCQQApplyBuddyTeamHeaderToView(UIView *headerView, UILabel *label);
UIImage *ZCQQAIOInputBackgroundImage(void);
UIImage *ZCQQBlueButtonBackgroundImage(void);
