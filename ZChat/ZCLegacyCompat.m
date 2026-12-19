#import <Foundation/Foundation.h>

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
