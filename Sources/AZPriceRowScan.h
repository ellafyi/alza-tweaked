// Pixel scan behind AZInlinePlacement (Foundation only so the off-device tests can run it).

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    NSInteger x, y, width, height;
} AZPixelRect;

/// In an RGBA8 bitmap (row-major, top row first) finds the first run of rows containing Alza's red price text in
/// the left part of the image, and the area of uniform background to its right (where HomeCredit was). The area
/// extends down to the green Price Guarantee checkmark below the price when there is one.
/// Returns NO when there is no price text or less than `minFreeWidth` x `minFreeHeight` of free room.
BOOL AZFindPriceRow(const uint8_t *rgba, NSInteger width, NSInteger height, NSInteger bytesPerRow,
                    NSInteger minFreeWidth, NSInteger minFreeHeight, AZPixelRect *price, AZPixelRect *room);

NS_ASSUME_NONNULL_END
