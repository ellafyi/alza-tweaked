#import <UIKit/UIKit.h>

static const CGFloat kAZHlidacLogoWidth = 184.0;
static const CGFloat kAZHlidacLogoHeight = 29.0;

@interface AZHlidacLogo : NSObject
+ (void)drawInContext:(CGContextRef)ctx left:(CGFloat)left top:(CGFloat)top height:(CGFloat)height dark:(BOOL)dark;
+ (CGFloat)scaledWidthForHeight:(CGFloat)height;
@end
