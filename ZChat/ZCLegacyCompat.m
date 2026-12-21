#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// iOS 6 才为容器类提供下标语法对应的实现方法，iOS 5 上需要补齐，
// 否则代码中的 dict[key] / array[index] 会触发 unrecognized selector。

@implementation NSDictionary (ZCLegacySubscript)
- (id)objectForKeyedSubscript:(id)key {
    return key ? [self objectForKey:key] : nil;
}
@end

@implementation NSMutableDictionary (ZCLegacySubscript)
- (void)setObject:(id)obj forKeyedSubscript:(id<NSCopying>)key {
    if (!key) {
        return;
    }
    if (obj) {
        [self setObject:obj forKey:key];
    } else {
        [self removeObjectForKey:key];
    }
}
@end

@implementation NSArray (ZCLegacySubscript)
- (id)objectAtIndexedSubscript:(NSUInteger)idx {
    return [self objectAtIndex:idx];
}
@end

@implementation NSMutableArray (ZCLegacySubscript)
- (void)setObject:(id)obj atIndexedSubscript:(NSUInteger)idx {
    if (!obj) {
        [self removeObjectAtIndex:idx];
        return;
    }
    if (idx < self.count) {
        [self replaceObjectAtIndex:idx withObject:obj];
    } else {
        [self addObject:obj];
    }
}
@end

// iOS 4 不会回调 viewDidLayoutSubviews（iOS 5 才引入），导致依赖它排版
// 的页面在 iOS 4 上布局不生效。这里在 iOS 4 上补齐空实现，并在
// viewDidAppear: 后主动调用一次，让各页面的排版逻辑正常执行。
static void ZCLegacyNoopViewDidLayoutSubviews(id self, SEL _cmd) {
}

@implementation UIViewController (ZCLegacyLayoutCompat)
+ (void)load {
    if ([[UIViewController class] instancesRespondToSelector:@selector(viewDidLayoutSubviews)]) {
        return;
    }
    class_addMethod([UIViewController class],
                    @selector(viewDidLayoutSubviews),
                    (IMP)ZCLegacyNoopViewDidLayoutSubviews,
                    "v@:");
    Method original = class_getInstanceMethod(self, @selector(viewDidAppear:));
    Method swizzled = class_getInstanceMethod(self, @selector(zc_legacy_viewDidAppear:));
    if (original && swizzled) {
        method_exchangeImplementations(original, swizzled);
    }
}

- (void)zc_legacy_viewDidAppear:(BOOL)animated {
    [self zc_legacy_viewDidAppear:animated];
    [self viewDidLayoutSubviews];
}
@end
