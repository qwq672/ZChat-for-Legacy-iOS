#import <UIKit/UIKit.h>
#import "ZCContact.h"

@interface ZCGroupInfoViewController : UIViewController

- (instancetype)initWithGroupKey:(NSString *)groupKey groupName:(NSString *)groupName;
- (instancetype)initWithGroup:(ZCContact *)group;

@end
