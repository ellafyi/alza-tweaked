// Embeds a tweak view into an app screen's page content: the view sits above the content of the screen's
// main vertical scroll view (the UIScrollView behind a SwiftUI ScrollView/List) inside an extra top content
// inset, so it scrolls with the page and pushes the page down instead of floating over it.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Largest visible vertical scroll view covering most of `root`, or nil (e.g. while the screen is loading).
UIScrollView *_Nullable AZMainScrollView(UIView *root);

@interface AZScrollSlot : NSObject
/// `heightForWidth` returns the embedded view's height for the available width.
- (instancetype)initWithView:(UIView *)view
                    rootView:(UIView *)rootView
              heightForWidth:(CGFloat (^)(CGFloat width))heightForWidth NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
/// Finds/follows the main scroll view (SwiftUI replaces it e.g. when a screen finishes loading) and keeps
/// the inset and frame in sync; re-checked periodically while attached. Returns NO when no scroll view exists.
- (BOOL)update;
- (void)detach;
@property (nonatomic, weak, readonly, nullable) UIScrollView *scrollView;
/// Called when the view moves into or out of a scroll view (owners fall back to another placement).
@property (nonatomic, copy, nullable) void (^attachmentChanged)(BOOL embedded);
@end

NS_ASSUME_NONNULL_END
