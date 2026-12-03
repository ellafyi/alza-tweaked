// Embeds a tweak view into an app screen's page content: the screen's view controller gets extra top safe
// area (SwiftUI insets its ScrollView by the safe area and resets UIKit content insets), and the view sits in
// that space inside the main vertical scroll view, so it scrolls with the page and pushes the page down
// instead of floating over it. Navigation bar buttons are outside the screen's view and do not move.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AZScrollSlot : NSObject
/// `heightForWidth` returns the embedded view's height for the available width.
- (instancetype)initWithView:(UIView *)view
          hostViewController:(UIViewController *)host
              heightForWidth:(CGFloat (^)(CGFloat width))heightForWidth NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
/// Finds/follows the main scroll view (SwiftUI replaces it e.g. when a screen finishes loading) and keeps
/// the reserved space and frame in sync; re-checked periodically while attached. Returns NO when no scroll
/// view exists or the screen does not honour the reserved space.
- (BOOL)update;
- (void)detach;
@property (nonatomic, weak, readonly, nullable) UIScrollView *scrollView;
/// Called when the view moves into or out of a scroll view (owners fall back to another placement).
@property (nonatomic, copy, nullable) void (^attachmentChanged)(BOOL embedded);
@end

NS_ASSUME_NONNULL_END
