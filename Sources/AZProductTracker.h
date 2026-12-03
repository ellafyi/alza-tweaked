// Replaces the Android Compose/GodFragment plumbing: works out which screen shows which product
// (from the app's own network traffic + view controller appearance) and attaches the floating
// product panel (price history chart + benefit prices button) to that screen.

#import <UIKit/UIKit.h>
#import "AZProductSignals.h"

NS_ASSUME_NONNULL_BEGIN

@interface AZProductTracker : NSObject
/// Called from the -[UIViewController viewDidAppear:] hook.
+ (void)viewControllerDidAppear:(UIViewController *)viewController;
@end

/// Floating panel attached to a product screen.
@interface AZProductDock : UIView
@property (nonatomic, copy, readonly) NSString *commodityId;
+ (void)attachToViewController:(UIViewController *)viewController commodityId:(NSString *)commodityId;
@end

NS_ASSUME_NONNULL_END
