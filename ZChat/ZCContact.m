#import "ZCContact.h"

@implementation ZCContact

@synthesize displayName = _displayName;

- (NSString *)displayName {
    if (_displayName.length > 0) {
        return _displayName;
    }
    return self.username ?: @"";
}

@end
