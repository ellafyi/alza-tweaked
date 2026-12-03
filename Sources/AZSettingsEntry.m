#import "AZSettingsEntry.h"
#import <objc/runtime.h>
#import "AZCore.h"
#import "AZSettingsViewController.h"
#import "AZUI.h"

static const void *kEntryItemKey = &kEntryItemKey;

@implementation AZSettingsEntry

+ (void)open:(id)sender {
    [AZSettingsViewController presentIfNeeded];
}

/// The screen is a SwiftUI NavigationStack page in a real UINavigationController: the gear becomes a native
/// bar button next to Alza's own items. SwiftUI may rewrite the navigation item when its toolbar updates,
/// so the item is re-added while the screen is visible.
+ (void)ensureItemOnViewController:(UIViewController *)vc {
    UIBarButtonItem *item = objc_getAssociatedObject(vc, kEntryItemKey);
    if (!item) return;
    NSArray<UIBarButtonItem *> *items = vc.navigationItem.rightBarButtonItems ?: @[];
    if (![items containsObject:item]) vc.navigationItem.rightBarButtonItems = [items arrayByAddingObject:item];
}

+ (void)attachToViewController:(UIViewController *)vc {
    if (!vc.isViewLoaded || [vc conformsToProtocol:@protocol(AZOwnViewController)]) return;
    if (!objc_getAssociatedObject(vc, kEntryItemKey)) {
        UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                                                 style:UIBarButtonItemStylePlain
                                                                target:self
                                                                action:@selector(open:)];
        item.accessibilityLabel = AZCore.isSlovak ? @"ellafyi – Rozšírenie pre Alzu" : @"ellafyi – Rozšíření pro Alzu";
        objc_setAssociatedObject(vc, kEntryItemKey, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIViewController *weakVC = vc;
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
            UIViewController *strongVC = weakVC;
            if (!strongVC) {
                [timer invalidate];
                return;
            }
            if (strongVC.view.window) [self ensureItemOnViewController:strongVC];
        }];
        AZLog(@"settings bar button added to %@", NSStringFromClass(vc.class));
    }
    [self ensureItemOnViewController:vc];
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
