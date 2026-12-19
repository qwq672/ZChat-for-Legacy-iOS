#import <UIKit/UIKit.h>
#import "ZCContact.h"

@interface ZCFriendInfoViewController : UIViewController

@property (nonatomic, copy) NSString *groupID;
@property (nonatomic, copy) NSString *memberRole;
@property (nonatomic, copy) NSString *currentUserGroupRole;

- (instancetype)initWithUserID:(NSString *)userID
                          name:(NSString *)name
                        avatar:(NSString *)avatar
                      isFriend:(BOOL)isFriend;

@end
