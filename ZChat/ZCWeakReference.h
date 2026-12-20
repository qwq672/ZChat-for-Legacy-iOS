#import <Foundation/Foundation.h>

// Zeroing weak reference for iOS 4, where ARC supports strong references but
// not the __weak runtime. The returned box is safe to retain by a block.
@interface ZCWeakReference : NSObject
+ (instancetype)referenceWithObject:(id)object;
- (id)object;
@end
