#import "AZSettingsEntry.h"
#import <objc/runtime.h>
#import "AZCore.h"
#import "AZDraw.h"
#import "AZSettingsViewController.h"
#import "AZUI.h"

static const void *kEntryButtonKey = &kEntryButtonKey;
static const CGFloat kButtonSize = 44.0;

@interface AZSettingsEntryButton : UIButton
@end

@implementation AZSettingsEntryButton

+ (instancetype)entryButton {
    AZSettingsEntryButton *b = [self buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    [b setImage:[UIImage systemImageNamed:@"gearshape" withConfiguration:cfg] forState:UIControlStateNormal];
    b.tintColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return AZColor(AZIsDark(t) ? 0xF3F4F6 : 0x111827);
    }];
    // Same look as Alza's round top bar buttons
    b.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return AZIsDark(t) ? AZColor(0x1E1E1E) : UIColor.whiteColor;
    }];
    b.layer.cornerRadius = kButtonSize / 2;
    b.layer.borderWidth = 0.5;
    b.layer.shadowColor = UIColor.blackColor.CGColor;
    b.layer.shadowOpacity = 0.12;
    b.layer.shadowRadius = 6;
    b.layer.shadowOffset = CGSizeMake(0, 2);
    [b updateBorder];
    b.accessibilityLabel = AZCore.isSlovak ? @"ellafyi – Rozšírenie pre Alzu" : @"ellafyi – Rozšíření pro Alzu";
    [b addTarget:b action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)updateBorder {
    self.layer.borderColor = AZColor(AZIsDark(self.traitCollection) ? 0x333333 : 0xE5E5EA).CGColor;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self updateBorder];
}

- (void)open {
    [AZSettingsViewController presentIfNeeded];
}

@end

@implementation AZSettingsEntry

+ (void)attachToViewController:(UIViewController *)vc {
    if (!vc.isViewLoaded || [vc conformsToProtocol:@protocol(AZOwnViewController)]) return;
    UIView *root = vc.view;
    AZSettingsEntryButton *button = objc_getAssociatedObject(vc, kEntryButtonKey);
    if (!button) {
        button = [AZSettingsEntryButton entryButton];
        button.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:button];
        UILayoutGuide *safe = root.safeAreaLayoutGuide;
        [NSLayoutConstraint activateConstraints:@[
            [button.topAnchor constraintEqualToAnchor:safe.topAnchor],
            [button.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
            [button.widthAnchor constraintEqualToConstant:kButtonSize],
            [button.heightAnchor constraintEqualToConstant:kButtonSize],
        ]];
        objc_setAssociatedObject(vc, kEntryButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        AZLog(@"settings button added to %@", NSStringFromClass(vc.class));
    }
    [root bringSubviewToFront:button];
}

+ (void)attachToTopViewControllerAfterTransition {
    UIViewController *top = AZTopViewController();
    if (!top) return;
    id<UIViewControllerTransitionCoordinator> tc = top.transitionCoordinator;
    if (tc) {
        [tc animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self attachToTopViewControllerAfterTransition]; });
        }];
        return;
    }
    [self attachToViewController:top];
}

+ (void)noteSettingsScreenActivity {
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self attachToTopViewControllerAfterTransition];
        });
    });
}

+ (void)viewControllerDidAppear:(UIViewController *)viewController {
    static NSSet<NSString *> *titles;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Alza's own titles for Menu → Settings & Security (Kotlin string defaults of labelSettingsAndSecurity)
        titles = [NSSet setWithArray:@[@"nastavení a zabezpečení", @"nastavenie a zabezpečenie",
                                       @"settings and security", @"einstellungen und sicherheit"]];
    });
    NSString *title = viewController.navigationItem.title ?: viewController.title;
    if (title.length && [titles containsObject:title.lowercaseString]) [self attachToViewController:viewController];
}

@end
