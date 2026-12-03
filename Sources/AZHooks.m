// Runtime hooks (plain Objective-C runtime, no Cydia Substrate dependency so the dylib can be
// injected into a sideloaded IPA as well as loaded by a jailbreak tweak loader).
//
// Android patch hook → iOS hook:
//   ShareCommand.Companion.share(text)  → -[UIActivityViewController initWithActivityItems:…],
//                                         item sources, UIPasteboard writers
//   ProductDetailParams / GodFragment    → AZURLProtocol (product requests) + -[UIViewController viewDidAppear:]
//   ProductPrices.getAlternativePrice()  → AZURLProtocol (detailPriceInfo response, compact mode)
//   Settings screen Compose injection    → shake gesture / panel long-press / ⚙︎ in the dialog

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "AZCore.h"
#import "AZURLProtocol.h"
#import "AZProductTracker.h"
#import "AZSettingsViewController.h"

static BOOL AZClassImplements(Class cls, SEL sel) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned int i = 0; i < count && !found; i++) found = method_getName(methods[i]) == sel;
    free(methods);
    return found;
}

/// Replaces `sel` on `cls`; if the method is inherited, an override is added so the superclass is untouched.
static BOOL AZHook(Class cls, SEL sel, IMP replacement, IMP *orig) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        AZLog(@"hook target missing: %@ %@", NSStringFromClass(cls), NSStringFromSelector(sel));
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

// MARK: - Text processing for share / copy

/// Shared/copied Alza texts always carry a product link; plain copies that merely mention Alza stay untouched.
static BOOL AZContainsAlzaLink(NSString *s) {
    if (s.length == 0) return NO;
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:@"https?://(?:www\\.|m\\.)?alza\\.(?:cz|sk)/"
                                                       options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)] != nil;
}

static NSString *AZProcessString(NSString *s) {
    if (AZCore.suppressPasteboardProcessing || !AZContainsAlzaLink(s)) return s;
    NSString *out = [AZCore processSharedText:s];
    if (![out isEqualToString:s]) AZLog(@"rewrote shared text: %@", out);
    return out;
}

static id AZProcessObject(id obj) {
    if ([obj isKindOfClass:NSString.class]) return AZProcessString(obj);
    if ([obj isKindOfClass:NSAttributedString.class]) {
        NSString *s = [obj string];
        NSString *p = AZProcessString(s);
        return [p isEqualToString:s] ? obj : [[NSAttributedString alloc] initWithString:p];
    }
    if ([obj isKindOfClass:NSURL.class]) {
        NSURL *url = obj;
        if (![AZURLProtocol isAlzaHost:url.host]) return obj;
        NSString *p = AZProcessString(url.absoluteString);
        return [NSURL URLWithString:p] ?: obj;
    }
    return obj;
}

static BOOL AZIsTextType(NSString *type) {
    return [type isEqualToString:@"public.utf8-plain-text"] || [type isEqualToString:@"public.plain-text"]
        || [type isEqualToString:@"public.text"] || [type isEqualToString:@"public.url"];
}

static id AZProcessPasteboardValue(NSString *type, id value) {
    if ([value isKindOfClass:NSData.class] && AZIsTextType(type)) {
        NSString *s = [[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding];
        NSString *p = s ? AZProcessString(s) : nil;
        return (p && ![p isEqualToString:s]) ? [p dataUsingEncoding:NSUTF8StringEncoding] : value;
    }
    return AZProcessObject(value);
}

static NSArray *AZProcessPasteboardItems(NSArray<NSDictionary *> *items) {
    if (AZCore.suppressPasteboardProcessing) return items;
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:items.count];
    for (NSDictionary *item in items) {
        if (![item isKindOfClass:NSDictionary.class]) {
            [out addObject:item];
            continue;
        }
        NSMutableDictionary *copy = [NSMutableDictionary dictionaryWithCapacity:item.count];
        [item enumerateKeysAndObjectsUsingBlock:^(NSString *type, id value, BOOL *stop) {
            copy[type] = AZProcessPasteboardValue(type, value);
        }];
        [out addObject:copy];
    }
    return out;
}

// MARK: - UIActivityViewController (ShareCommand.share)

static NSMutableSet<NSString *> *gHookedItemSources;

/// Wraps -activityViewController:itemForActivityType: of an item source class (once per implementing class).
static void AZHookItemSourceClass(Class cls) {
    SEL sel = @selector(activityViewController:itemForActivityType:);
    Class impl = cls;
    while (impl && !AZClassImplements(impl, sel)) impl = class_getSuperclass(impl);
    if (!impl) return;
    @synchronized (gHookedItemSources) {
        NSString *name = NSStringFromClass(impl);
        if ([gHookedItemSources containsObject:name]) return;
        [gHookedItemSources addObject:name];
    }
    Method m = class_getInstanceMethod(impl, sel);
    IMP orig = method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^id(id self_, UIActivityViewController *avc, UIActivityType type) {
        id item = ((id (*)(id, SEL, id, id))orig)(self_, sel, avc, type);
        return AZProcessObject(item);
    }));
}

static id (*orig_AVC_init)(id, SEL, NSArray *, NSArray *);
static id hook_AVC_init(UIActivityViewController *self, SEL _cmd, NSArray *items, NSArray *activities) {
    NSMutableArray *processed = [NSMutableArray arrayWithCapacity:items.count];
    for (id item in items) {
        if ([item conformsToProtocol:@protocol(UIActivityItemSource)]) AZHookItemSourceClass(object_getClass(item));
        [processed addObject:AZProcessObject(item)];
    }
    return orig_AVC_init(self, _cmd, processed, activities);
}

// MARK: - UIPasteboard (copied links)
//
// UIPasteboard is a class cluster (_UIConcretePasteboard); every class that implements a writer gets
// its own block-based replacement capturing its own original IMP, so super calls never recurse.

#define AZ_PB_HOOK(SELECTOR, BLOCK_TYPE, ...)                                              \
    do {                                                                                 \
        SEL sel = @selector(SELECTOR);                                                   \
        if (AZClassImplements(cls, sel)) {                                               \
            Method m = class_getInstanceMethod(cls, sel);                                \
            BLOCK_TYPE orig = (BLOCK_TYPE)method_getImplementation(m);                   \
            method_setImplementation(m, imp_implementationWithBlock(__VA_ARGS__));       \
        }                                                                                \
    } while (0)

static void AZHookPasteboardClass(Class cls) {
    if (!cls) return;
    typedef void (*Fn1)(id, SEL, id);
    typedef void (*Fn2)(id, SEL, id, id);
    AZ_PB_HOOK(setString:, Fn1, ^(id self_, NSString *s) { orig(self_, sel, AZProcessString(s)); });
    AZ_PB_HOOK(setURL:, Fn1, ^(id self_, NSURL *url) { orig(self_, sel, AZProcessObject(url)); });
    AZ_PB_HOOK(setStrings:, Fn1, ^(id self_, NSArray *strings) {
        NSMutableArray *out = [NSMutableArray arrayWithCapacity:strings.count];
        for (id s in strings) [out addObject:AZProcessObject(s)];
        orig(self_, sel, out);
    });
    AZ_PB_HOOK(setItems:, Fn1, ^(id self_, NSArray *items) { orig(self_, sel, AZProcessPasteboardItems(items)); });
    AZ_PB_HOOK(addItems:, Fn1, ^(id self_, NSArray *items) { orig(self_, sel, AZProcessPasteboardItems(items)); });
    AZ_PB_HOOK(setItems:options:, Fn2, ^(id self_, NSArray *items, NSDictionary *options) {
        orig(self_, sel, AZProcessPasteboardItems(items), options);
    });
    AZ_PB_HOOK(setValue:forPasteboardType:, Fn2, ^(id self_, id value, NSString *type) {
        orig(self_, sel, AZProcessPasteboardValue(type, value), type);
    });
    AZ_PB_HOOK(setData:forPasteboardType:, Fn2, ^(id self_, NSData *data, NSString *type) {
        orig(self_, sel, AZProcessPasteboardValue(type, data), type);
    });
}

// MARK: - NSURLSession (install AZURLProtocol into app sessions, e.g. Ktor Darwin engine)

static NSURLSession *(*orig_session_cfg)(id, SEL, NSURLSessionConfiguration *);
static NSURLSession *hook_session_cfg(id self, SEL _cmd, NSURLSessionConfiguration *cfg) {
    AZInstallProtocolInConfiguration(cfg);
    return orig_session_cfg(self, _cmd, cfg);
}

static NSURLSession *(*orig_session_cfg_delegate)(id, SEL, NSURLSessionConfiguration *, id, NSOperationQueue *);
static NSURLSession *hook_session_cfg_delegate(id self, SEL _cmd, NSURLSessionConfiguration *cfg, id delegate, NSOperationQueue *queue) {
    AZInstallProtocolInConfiguration(cfg);
    return orig_session_cfg_delegate(self, _cmd, cfg, delegate, queue);
}

// MARK: - UIViewController (screen tracking)

static void (*orig_VC_viewDidAppear)(id, SEL, BOOL);
static void hook_VC_viewDidAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    orig_VC_viewDidAppear(self, _cmd, animated);
    [AZProductTracker viewControllerDidAppear:self];
}

// MARK: - UIWindow (shake → settings)

static void (*orig_Window_motionEnded)(id, SEL, UIEventSubtype, UIEvent *);
static void hook_Window_motionEnded(UIWindow *self, SEL _cmd, UIEventSubtype motion, UIEvent *event) {
    orig_Window_motionEnded(self, _cmd, motion, event);
    if (motion == UIEventSubtypeMotionShake) {
        dispatch_async(dispatch_get_main_queue(), ^{ [AZSettingsViewController presentIfNeeded]; });
    }
}

__attribute__((constructor)) static void AZInit(void) {
    @autoreleasepool {
        gHookedItemSources = [NSMutableSet set];
        [NSURLProtocol registerClass:AZURLProtocol.class];

        Class sessionMeta = object_getClass(NSURLSession.class);
        AZHook(sessionMeta, @selector(sessionWithConfiguration:), (IMP)hook_session_cfg, (IMP *)&orig_session_cfg);
        AZHook(sessionMeta, @selector(sessionWithConfiguration:delegate:delegateQueue:),
               (IMP)hook_session_cfg_delegate, (IMP *)&orig_session_cfg_delegate);

        AZHook(UIViewController.class, @selector(viewDidAppear:), (IMP)hook_VC_viewDidAppear, (IMP *)&orig_VC_viewDidAppear);
        AZHook(UIActivityViewController.class, @selector(initWithActivityItems:applicationActivities:),
               (IMP)hook_AVC_init, (IMP *)&orig_AVC_init);

        AZHookPasteboardClass(UIPasteboard.class);
        AZHookPasteboardClass(objc_getClass("_UIConcretePasteboard"));

        AZHook(UIWindow.class, @selector(motionEnded:withEvent:), (IMP)hook_Window_motionEnded, (IMP *)&orig_Window_motionEnded);

        AZLog(@"loaded into %@", NSBundle.mainBundle.bundleIdentifier);
    }
}
