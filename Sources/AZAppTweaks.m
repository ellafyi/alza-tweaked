// iOS counterparts of upstream's AlzaHideAlzeePatch, AlzaUiTweaksPatch and the referral part of
// AlzaFxAlzaPatch. The iOS app shares the Kotlin core with Android (Kotlin/Native, exported to ObjC as
// `Shared…` classes) but renders with SwiftUI:
//
//   Android hook                                   → iOS hook
//   remote "isChristmasModeEnabled" (splash setup)  → -[AppCommon.FirebaseRemoteConfigSdkTools getBooleanKey:]
//   remote "isMagicButtonHideEnabled" (Alzee)       → same, forced on while hiding
//   SharedPreferences "button_visibility_key"       → -[NSUserDefaults objectForKey:/boolForKey:] (Kotlin
//                                                     multiplatform-settings NSUserDefaultsSettings)
//   Compose MotionDurationScale                     → UIWindow layer speed (UIKit/Core Animation transitions)
//   ProductDetailReferralShareParams.getShareUrl    → -[SharedProductDetailReferralShareViewState shareUrl /
//   + "Odesláno z aplikace Alza:" preview label        previewReferralMessage] (read by the SwiftUI dialog)
//   referral settings store "productDetailReferralShare" → NSUserDefaults (see AZCore)

#import <UIKit/UIKit.h>
#import "AZAppTweaks.h"
#import "AZRuntime.h"

// MARK: - Firebase Remote Config flags

static BOOL (*orig_RC_getBoolean)(id, SEL, NSString *);
static BOOL hook_RC_getBoolean(id self, SEL _cmd, NSString *key) {
    BOOL value = orig_RC_getBoolean(self, _cmd, key);
    BOOL filtered = [AZCore filterRemoteConfigBool:value forKey:key];
    if (filtered != value) AZLog(@"remote config %@: %d -> %d", key, value, filtered);
    return filtered;
}

// MARK: - NSUserDefaults (Alzee visibility preference, app suites)

static NSHashTable<NSUserDefaults *> *gAlzeeDefaults; // weak: instances Alza reads the Alzee preference from
static NSMutableOrderedSet<NSString *> *gAppSuiteNames;

static inline BOOL AZIsAlzeeKey(NSString *key) {
    return key.length == 21 && [key isEqualToString:AZAlzeeVisibilityDefaultsKey];
}

static void AZNoteAlzeeDefaults(NSUserDefaults *defaults) {
    @synchronized (gAlzeeDefaults) { [gAlzeeDefaults addObject:defaults]; }
}

static id (*orig_UD_objectForKey)(id, SEL, NSString *);
static id hook_UD_objectForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    if (AZIsAlzeeKey(key)) {
        AZNoteAlzeeDefaults(self);
        if (AZCore.isAlzeeHidden) return @NO;
    }
    return orig_UD_objectForKey(self, _cmd, key);
}

static BOOL (*orig_UD_boolForKey)(id, SEL, NSString *);
static BOOL hook_UD_boolForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    if (AZIsAlzeeKey(key)) {
        AZNoteAlzeeDefaults(self);
        if (AZCore.isAlzeeHidden) return NO;
    }
    return orig_UD_boolForKey(self, _cmd, key);
}

static id (*orig_UD_initWithSuiteName)(id, SEL, NSString *);
static id hook_UD_initWithSuiteName(id self, SEL _cmd, NSString *suiteName) {
    id result = orig_UD_initWithSuiteName(self, _cmd, suiteName);
    if (result && suiteName.length && ![suiteName isEqualToString:AZTweakDefaultsSuiteName]) {
        @synchronized (gAppSuiteNames) { [gAppSuiteNames addObject:suiteName]; }
    }
    return result;
}

NSArray<NSUserDefaults *> *AZAppDefaults(void) {
    NSMutableArray<NSUserDefaults *> *result = [NSMutableArray arrayWithObject:NSUserDefaults.standardUserDefaults];
    NSArray<NSString *> *suites;
    @synchronized (gAppSuiteNames) { suites = gAppSuiteNames.array; }
    for (NSString *suite in suites) {
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:suite];
        if (d) [result addObject:d];
    }
    return result;
}

void AZAlzeeSettingDidChange(void) {
    NSArray<NSUserDefaults *> *targets;
    @synchronized (gAlzeeDefaults) { targets = gAlzeeDefaults.allObjects; }
    // multiplatform-settings listeners re-read the key (through the hooks above) on this notification.
    for (NSUserDefaults *d in targets) {
        [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:d];
    }
}

// MARK: - Animation speed

static float AZLayerSpeed(void) {
    double scale = AZCore.animationDurationScale;
    return scale < 0.01 ? 100.0f : (float)(1.0 / scale); // "off": transitions finish within a few ms
}

static void AZApplyAnimationSpeedToWindow(UIWindow *window, float speed) {
    if (window.layer.speed != speed) window.layer.speed = speed;
}

static void AZApplyAnimationSpeed(void) {
    float speed = AZLayerSpeed();
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) AZApplyAnimationSpeedToWindow(w, speed);
    }
}

// MARK: - AlzaPlus+ referral share dialog (Kotlin/Native view state read by SwiftUI)

static NSString *(*orig_RS_shareUrl)(id, SEL);
static NSString *hook_RS_shareUrl(id self, SEL _cmd) {
    NSString *url = orig_RS_shareUrl(self, _cmd);
    return [url isKindOfClass:NSString.class] ? [AZCore rewriteUrlToFxAlzaIfEnabled:url] : url;
}

static NSString *(*orig_RS_preview)(id, SEL);
static NSString *hook_RS_preview(id self, SEL _cmd) {
    NSString *text = orig_RS_preview(self, _cmd);
    return [text isKindOfClass:NSString.class] ? [AZCore processReferralPreviewText:text] : text;
}

static BOOL gDeferredHooksDone;

void AZInstallDeferredAppTweakHooks(void) {
    if (gDeferredHooksDone) return;
    Class state = objc_getClass("SharedProductDetailReferralShareViewState");
    if (!state) {
        gDeferredHooksDone = YES;
        AZLog(@"referral share view state class not found");
        return;
    }
    // Kotlin/Native attaches the exported methods at runtime; retry on a later screen until they exist.
    if (!class_getInstanceMethod(state, @selector(shareUrl))) return;
    gDeferredHooksDone = YES;
    AZHook(state, @selector(shareUrl), (IMP)hook_RS_shareUrl, (IMP *)&orig_RS_shareUrl);
    AZHook(state, NSSelectorFromString(@"previewReferralMessage"), (IMP)hook_RS_preview, (IMP *)&orig_RS_preview);
}

// MARK: - Install

void AZInstallAppTweakHooks(void) {
    gAlzeeDefaults = [NSHashTable weakObjectsHashTable];
    gAppSuiteNames = [NSMutableOrderedSet orderedSet];

    AZHook(objc_getClass("_TtC9AppCommon28FirebaseRemoteConfigSdkTools"), NSSelectorFromString(@"getBooleanKey:"),
           (IMP)hook_RC_getBoolean, (IMP *)&orig_RC_getBoolean);

    AZHook(NSUserDefaults.class, @selector(objectForKey:), (IMP)hook_UD_objectForKey, (IMP *)&orig_UD_objectForKey);
    AZHook(NSUserDefaults.class, @selector(boolForKey:), (IMP)hook_UD_boolForKey, (IMP *)&orig_UD_boolForKey);
    AZHook(NSUserDefaults.class, @selector(initWithSuiteName:), (IMP)hook_UD_initWithSuiteName, (IMP *)&orig_UD_initWithSuiteName);

    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserverForName:UIWindowDidBecomeVisibleNotification object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) {
        if ([n.object isKindOfClass:UIWindow.class]) AZApplyAnimationSpeedToWindow(n.object, AZLayerSpeed());
    }];
    [nc addObserverForName:AZSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) { AZApplyAnimationSpeed(); }];
}
