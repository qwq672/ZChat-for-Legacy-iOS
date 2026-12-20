#import "ZCWeakReference.h"
#import <objc/runtime.h>

@interface ZCWeakState : NSObject
@property (nonatomic, assign) id target;
@end
@implementation ZCWeakState
@end

// Only the target owns its lifetime token through an association. The shared
// state is retained by reference boxes, not by the target's retain cycle.
@interface ZCWeakLifetimeToken : NSObject
@property (nonatomic, strong) ZCWeakState *state;
@end
@implementation ZCWeakLifetimeToken
- (void)dealloc {
    self.state.target = nil;
}
@end

@interface ZCWeakReference ()
@property (nonatomic, strong) ZCWeakState *state;
@end

@implementation ZCWeakReference

static char ZCWeakLifetimeAssociationKey;

+ (instancetype)referenceWithObject:(id)object {
    if (!object) return nil;
    ZCWeakState *state = nil;
    @synchronized ([ZCWeakReference class]) {
        ZCWeakLifetimeToken *token = objc_getAssociatedObject(object, &ZCWeakLifetimeAssociationKey);
        if (!token) {
            state = [[ZCWeakState alloc] init];
            state.target = object;
            token = [[ZCWeakLifetimeToken alloc] init];
            token.state = state;
            objc_setAssociatedObject(object, &ZCWeakLifetimeAssociationKey, token, OBJC_ASSOCIATION_RETAIN);
        } else {
            state = token.state;
        }
    }
    ZCWeakReference *reference = [[self alloc] init];
    reference.state = state;
    return reference;
}

- (id)object {
    return self.state.target;
}

@end
