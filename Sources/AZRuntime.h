// Plain Objective-C runtime hooking (no Cydia Substrate dependency so the dylib can be injected into a
// sideloaded IPA as well as loaded by a jailbreak tweak loader).

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "AZCore.h"

static inline BOOL AZClassImplements(Class cls, SEL sel) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned int i = 0; i < count && !found; i++) found = method_getName(methods[i]) == sel;
    free(methods);
    return found;
}

/// Replaces `sel` on `cls`; if the method is inherited, an override is added so the superclass is untouched.
static inline BOOL AZHook(Class cls, SEL sel, IMP replacement, IMP *orig) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) {
        AZLog(@"hook target missing: %@ %@", cls ? NSStringFromClass(cls) : @"(nil)", NSStringFromSelector(sel));
        return NO;
    }
    if (AZClassImplements(cls, sel)) {
        *orig = method_setImplementation(m, replacement);
    } else {
        *orig = method_getImplementation(m);
        class_addMethod(cls, sel, replacement, method_getTypeEncoding(m));
    }
    return YES;
}
