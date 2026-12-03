// Text helpers mirroring android.graphics.Canvas#drawText(text, x, baselineY, paint).

#import <UIKit/UIKit.h>

static inline UIColor *AZColorARGB(uint32_t argb) {
    return [UIColor colorWithRed:((argb >> 16) & 0xFF) / 255.0
                           green:((argb >> 8) & 0xFF) / 255.0
                            blue:(argb & 0xFF) / 255.0
                           alpha:((argb >> 24) & 0xFF) / 255.0];
}

static inline UIColor *AZColor(uint32_t rgb) {
    return AZColorARGB(0xFF000000u | rgb);
}

static inline UIFont *AZFont(CGFloat size, BOOL bold) {
    return bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
}

static inline CGFloat AZTextWidth(NSString *text, UIFont *font) {
    return [text sizeWithAttributes:@{NSFontAttributeName: font}].width;
}

/// Draws text with its baseline at `baseline` (Android semantics).
static inline void AZDrawText(NSString *text, CGFloat x, CGFloat baseline, UIFont *font, UIColor *color) {
    [text drawAtPoint:CGPointMake(x, baseline - font.ascender)
       withAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: color}];
}

/// Android: centerY - (paint.descent() + paint.ascent()) / 2
static inline CGFloat AZCenteredBaseline(CGFloat centerY, UIFont *font) {
    return centerY + (font.ascender + font.descender) / 2.0;
}

static inline BOOL AZIsDark(UITraitCollection *traits) {
    return traits.userInterfaceStyle == UIUserInterfaceStyleDark;
}
