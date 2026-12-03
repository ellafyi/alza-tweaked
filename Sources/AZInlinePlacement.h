// Compact mode: puts the compact price chart where Alza's HomeCredit block was, i.e. in the free area to the
// right of the product price, inside the page's scroll content so it scrolls with the page.
//
// The price row is SwiftUI (no UIViews, and no accessibility nodes unless an assistive technology is on), so
// it is located from pixels: the product title is a UIKit text view (AlzaEshop.BaseTextView); a strip below it
// is rendered and the first run of Alza's red price text marks the price row.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AZInlinePlacement : NSObject
- (instancetype)initWithView:(UIView *)view hostViewController:(UIViewController *)host NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
/// Re-locates the price row and moves the view next to it; also re-checked periodically. NO when not found.
- (BOOL)update;
- (void)detach;
/// YES once the view sits next to the price; changes are reported through `placementChanged`.
@property (nonatomic, readonly) BOOL placed;
@property (nonatomic, copy, nullable) void (^placementChanged)(BOOL placed);
@end

NS_ASSUME_NONNULL_END
