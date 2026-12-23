#include <objc/runtime.h>

// iOS 4.x libobjc does not export the ARC runtime entry points that the
// compiler emits for -fobjc-arc (Xcode links libarclite for old targets,
// Theos does not). Provide compatible implementations in the executable so
// the binary can launch on iOS 4.2.1 without missing-symbol crashes.
// These are only used for memory management calls; each forwards to the
// traditional Objective-C retain/release/autorelease methods.

extern id objc_msgSend(id self, SEL op, ...);

static inline SEL ZCARCSel(const char *name) {
    return sel_registerName(name);
}

id objc_retain(id obj) {
    if (!obj) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, ZCARCSel("retain"));
}

void objc_release(id obj) {
    if (!obj) return;
    ((void (*)(id, SEL))objc_msgSend)(obj, ZCARCSel("release"));
}

id objc_autorelease(id obj) {
    if (!obj) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, ZCARCSel("autorelease"));
}

extern void *_Block_copy(const void *block);
id objc_retainBlock(id obj) {
    if (!obj) return nil;
#if __has_feature(objc_arc)
    return (__bridge id)_Block_copy((__bridge const void *)obj);
#else
    return (id)_Block_copy((const void *)obj);
#endif
}

id objc_retainAutorelease(id obj) {
    if (!obj) return nil;
    objc_retain(obj);
    return objc_autorelease(obj);
}

id objc_autoreleaseReturnValue(id obj) {
    return objc_autorelease(obj);
}

id objc_retainAutoreleasedReturnValue(id obj) {
    return objc_retain(obj);
}

id objc_retainAutoreleaseReturnValue(id obj) {
    return objc_retainAutorelease(obj);
}

void objc_storeStrong(id *location, id obj) {
    if (!location) return;
    id old = *location;
    if (old == obj) return;
    if (obj) objc_retain(obj);
    *location = obj;
    if (old) objc_release(old);
}
