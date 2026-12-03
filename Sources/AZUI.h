// Shared UIKit building blocks: modal card dialog (Android Dialog equivalent), padded labels, toast.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Marker for view controllers owned by the tweak (ignored by product tracking).
@protocol AZOwnViewController <NSObject>
@end

/// UILabel with content insets (Android TextView padding).
@interface AZLabel : UILabel
@property (nonatomic) UIEdgeInsets insets;
+ (instancetype)labelWithText:(nullable NSString *)text size:(CGFloat)size bold:(BOOL)bold color:(UIColor *)color;
@end

/// Centered rounded card over a dimmed background, scrollable when taller than the screen.
@interface AZDialogViewController : UIViewController <AZOwnViewController>
@property (nonatomic, readonly) UIStackView *contentStack; // vertical, 16pt padding
@property (nonatomic, readonly) BOOL dark;
@property (nonatomic, readonly) BOOL sk;
- (void)buildContent; // subclasses populate contentStack
- (void)presentFromTopViewController;
- (UIView *)dividerWithVerticalMargin:(CGFloat)margin;
@end

UIView *AZSpacer(CGFloat height);
UIView *AZFixedSize(UIView *view, CGFloat width, CGFloat height); // width/height <= 0 means unconstrained
void AZShowToast(NSString *message);
/// Writes to the general pasteboard without the tweak's own pasteboard processing.
void AZCopyToPasteboard(NSString *text);
UIWindow *_Nullable AZKeyWindow(void);
/// Visible leaf view controller (follows presentations, navigation/tab stacks and full-screen children).
UIViewController *_Nullable AZTopViewController(void);
/// Visible leaf below `start` (navigation/tab stacks, full-screen children; presentations optionally).
UIViewController *_Nullable AZLeafViewController(UIViewController *_Nullable start, BOOL followPresentations);

/// Configuration-based button (iOS 15+): title, padding, optional fill, corner radius and stroke.
UIButton *AZButton(NSString *title, UIFont *font, UIColor *foreground, UIColor *_Nullable background,
                   CGFloat cornerRadius, NSDirectionalEdgeInsets insets, UIColor *_Nullable stroke);

NS_ASSUME_NONNULL_END