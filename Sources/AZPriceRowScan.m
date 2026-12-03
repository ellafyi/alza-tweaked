#import "AZPriceRowScan.h"

static const NSInteger kMinRedPixelsPerRow = 2;
static const NSInteger kMaxGapRows = 3;      // anti-aliasing / descender gaps inside the price text
static const NSInteger kMaxScanDown = 140;   // free area is never taller than the old HomeCredit block

/// Alza's price red: #CA0505-ish in light mode, #EF4444 in dark mode.
static inline BOOL AZIsPriceRed(const uint8_t *p) {
    uint8_t r = p[0], g = p[1], b = p[2], a = p[3];
    return a > 128 && r > 140 && g < 90 && b < 90 && r > g + 80;
}

static inline BOOL AZSameColor(const uint8_t *p, const uint8_t *q) {
    return abs(p[0] - q[0]) < 10 && abs(p[1] - q[1]) < 10 && abs(p[2] - q[2]) < 10;
}

/// Alza's "Price Guarantee" checkmark/text olive green (#72952B; not the yellow rating stars).
static inline BOOL AZIsGuaranteeGreen(const uint8_t *p) {
    int r = p[0], g = p[1], b = p[2], a = p[3];
    return a > 128 && g > 100 && g > r + 20 && g > b + 60;
}

BOOL AZFindPriceRow(const uint8_t *rgba, NSInteger width, NSInteger height, NSInteger bytesPerRow,
                    NSInteger minFreeWidth, NSInteger minFreeHeight, AZPixelRect *price, AZPixelRect *room) {
    if (!rgba || width <= 0 || height <= 0) return NO;
    NSInteger leftLimit = width * 7 / 10; // the price is left-aligned; red badges on the right are not it

    // 1. First run of rows with red pixels (allowing short gaps)
    NSInteger top = -1, bottom = -1, minX = width, maxX = -1, gap = 0;
    for (NSInteger y = 0; y < height; y++) {
        const uint8_t *row = rgba + y * bytesPerRow;
        NSInteger count = 0, rowMin = width, rowMax = -1;
        for (NSInteger x = 0; x < leftLimit; x++) {
            if (AZIsPriceRed(row + x * 4)) {
                count++;
                if (x < rowMin) rowMin = x;
                if (x > rowMax) rowMax = x;
            }
        }
        if (count >= kMinRedPixelsPerRow) {
            if (top < 0) top = y;
            bottom = y;
            gap = 0;
            if (rowMin < minX) minX = rowMin;
            if (rowMax > maxX) maxX = rowMax;
        } else if (top >= 0 && ++gap > kMaxGapRows) {
            break;
        }
    }
    if (top < 0 || bottom - top < 8) return NO; // no price text (or just a stray red pixel row)

    // 2. Free area to the right: uniform background from the price's top downwards
    NSInteger x0 = MAX(maxX + 12, width * 45 / 100), x1 = width - 12;
    if (x1 - x0 < minFreeWidth) return NO;
    const uint8_t *background = rgba + top * bytesPerRow + (x1 - 1) * 4;
    NSInteger freeTop = MAX(0, top - 4), freeBottom = freeTop;
    for (NSInteger y = freeTop; y < MIN(height, freeTop + kMaxScanDown); y++) {
        const uint8_t *row = rgba + y * bytesPerRow;
        BOOL clean = YES;
        for (NSInteger x = x0; x < x1 && clean; x++) clean = AZSameColor(row + x * 4, background);
        if (!clean) break;
        freeBottom = y + 1;
    }
    if (freeBottom - freeTop < minFreeHeight) return NO;

    // 3. Bottom edge: the green Price Guarantee checkmark below the price (left column). The area right of it
    //    is empty, but transient overlays (the "Order by midnight…" bubble) may cover it while scanning.
    NSInteger greenTop = -1, greenBottom = -1;
    gap = 0;
    for (NSInteger y = bottom + 1; y < MIN(height, freeTop + kMaxScanDown); y++) {
        const uint8_t *row = rgba + y * bytesPerRow;
        NSInteger count = 0;
        for (NSInteger x = 0; x < width * 3 / 10; x++) count += AZIsGuaranteeGreen(row + x * 4) ? 1 : 0;
        if (count >= 3) {
            if (greenTop < 0) greenTop = y;
            greenBottom = y + 1;
            gap = 0;
        } else if (greenTop >= 0 && ++gap > kMaxGapRows) {
            break;
        }
    }
    if (greenTop >= 0 && greenBottom - greenTop >= 8) freeBottom = greenBottom; // align with the checkmark's bottom

    if (price) *price = (AZPixelRect){minX, top, maxX - minX + 1, bottom - top + 1};
    if (room) *room = (AZPixelRect){x0, freeTop, x1 - x0, freeBottom - freeTop};
    return YES;
}
