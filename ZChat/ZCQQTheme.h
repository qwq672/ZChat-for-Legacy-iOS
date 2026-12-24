#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// QQ 专版皮肤（0 经典 Classic / 1 紫色花语 Purple / 2 怀旧纸张 OldPaper / 3 工业时代 Industry）
NSInteger ZCQQCurrentSkin(void);
void ZCSetQQCurrentSkin(NSInteger skin);
NSString *ZCQQSkinName(NSInteger skin);

UIImage *ZCQQSkinBackgroundImage(void);
void ZCQQApplySkinBackgroundToTableView(UITableView *tableView);

// 已按气泡尾巴方向处理好的九宫格拉伸图：己方蓝渐变（尾右）、对方白渐变（尾左）
UIImage *ZCQQBubbleImage(BOOL outgoing);
UIImage *ZCQQImageFrameImage(void);
unsigned int ZCQQNavigationBarBaseHex(void);
