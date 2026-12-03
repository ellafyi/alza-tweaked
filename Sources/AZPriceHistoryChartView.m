#import "AZPriceHistoryChartView.h"
#import "AZCore.h"
#import "AZDraw.h"
#import "AZHlidacLogo.h"
#import "AZNetwork.h"

static const CGFloat kPadding = 12.0;
static const CGFloat kCompactHeight = 94.0;
static const uint32_t kGreen = 0x00A651;
static const uint32_t kOrange = 0xF59E0B;
static const uint32_t kNeutral = 0x9CA3AF;
static const uint32_t kRed = 0xEF4444;

@implementation AZPriceHistoryChartView {
    CGRect _cardRect;
    CGFloat _lastWidth;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
        _state = AZChartStateEmpty;
        _collapsed = AZCore.isLargeChartCollapsed;
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)]];
    }
    return self;
}

// MARK: Data binding (fetchData from AlzaPriceChartInjector)

- (void)loadCommodityId:(NSString *)commodityId {
    if (commodityId.length == 0 || [commodityId isEqualToString:@"0"]) {
        [self setState:AZChartStateEmpty];
        return;
    }
    BOOL changed = ![commodityId isEqualToString:_commodityId];
    if (!changed && (_data || _state == AZChartStateLoading)) return;
    _commodityId = [commodityId copy];
    _data = nil;

    if (!AZCore.isCountrySupported) {
        [self setState:AZChartStateUnsupportedCountry];
        return;
    }
    [self setState:AZChartStateLoading];

    __weak typeof(self) weakSelf = self;
    NSString *name = [AZCore productInfoForId:commodityId].name;
    [AZHlidacShopuClient.shared fetchPriceHistoryForCommodityId:commodityId productName:name callback:^(AZPriceHistoryData *data, NSError *error) {
        typeof(self) self_ = weakSelf;
        // Discard stale async response if the view was rebound to a different product
        if (!self_ || ![self_.commodityId isEqualToString:commodityId]) return;
        if (error || !data) {
            AZLog(@"fetchData onError: %@", error);
            [self_ setState:AZChartStateError];
            return;
        }
        self_->_data = data;
        [self_ setState:data.hasData ? AZChartStateLoaded : AZChartStateEmpty];
    }];
}

- (void)setState:(AZChartState)state {
    _state = state;
    [self setNeedsDisplay];
}

- (void)setCollapsed:(BOOL)collapsed {
    if (_collapsed == collapsed) return;
    _collapsed = collapsed;
    [AZCore setLargeChartCollapsed:collapsed];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay];
    if (self.heightDidChange) self.heightDidChange();
}

// MARK: Measuring

- (CGFloat)preferredHeight {
    if (AZCore.isCompactMode) return kCompactHeight;
    if (_collapsed) return 38.0;
    CGFloat width = self.bounds.size.width > 0 ? self.bounds.size.width : UIScreen.mainScreen.bounds.size.width;
    return floor(MAX(170.0, MIN(230.0, width * 0.52)));
}

- (CGSize)intrinsicContentSize {
    return CGSizeMake(UIViewNoIntrinsicMetric, [self preferredHeight]);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (fabs(self.bounds.size.width - _lastWidth) > 0.5) {
        _lastWidth = self.bounds.size.width;
        [self invalidateIntrinsicContentSize];
        [self setNeedsDisplay];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsDisplay];
}

// MARK: Touch

- (void)handleTap:(UITapGestureRecognizer *)tap {
    if (AZCore.isCompactMode) {
        [self openHlidacWeb];
        return;
    }
    CGPoint p = [tap locationInView:self];
    if (_collapsed) {
        // Tapping collapsed bar expands it
        [self setCollapsed:NO];
        return;
    }
    // Rightmost header toggle ("▼ Sbalit")
    if (p.y <= 42.0 && p.x >= self.bounds.size.width - kPadding - 50.0) {
        [self setCollapsed:YES];
        return;
    }
    [self openHlidacWeb];
}

- (void)openHlidacWeb {
    if (_commodityId.length == 0) return;
    NSString *url = [@"https://www.hlidacshopu.cz/app/?url=" stringByAppendingString:[AZCore productURLForId:_commodityId]];
    NSURL *u = [NSURL URLWithString:url];
    if (u) [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
}

// MARK: Drawing

- (NSString *)formatPrice:(double)price {
    static NSNumberFormatter *f0, *f2;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSNumberFormatter *(^make)(NSInteger) = ^NSNumberFormatter *(NSInteger fraction) {
            NSNumberFormatter *f = [NSNumberFormatter new];
            f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            f.numberStyle = NSNumberFormatterDecimalStyle;
            f.groupingSeparator = @" ";
            f.decimalSeparator = @",";
            f.minimumFractionDigits = fraction;
            f.maximumFractionDigits = fraction;
            f.roundingMode = NSNumberFormatterRoundHalfEven;
            return f;
        };
        f0 = make(0);
        f2 = make(2);
    });
    NSString *currency = AZCore.detectedCurrency;
    if ([currency isEqualToString:@"€"]) {
        return [[(price == floor(price) ? f0 : f2) stringFromNumber:@(price)] stringByAppendingString:@" €"];
    }
    return [NSString stringWithFormat:@"%@ %@", [f0 stringFromNumber:@(price)], currency];
}

- (BOOL)alzaHasDiscount {
    long long claimed = _data.claimedDiscount ? AZRound(_data.claimedDiscount.doubleValue) : 0;
    return claimed >= 1 || (_commodityId && [AZCore productInfoForId:_commodityId].hasDiscountBox);
}

- (long long)roundedRealChange {
    return AZRound([_data realPriceChangePercent]);
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    BOOL dark = AZIsDark(self.traitCollection);
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    BOOL compact = AZCore.isCompactMode;

    UIColor *bg = AZColor(dark ? 0x1E1E1E : 0xF7F7F8);
    UIColor *border = AZColor(dark ? 0x333333 : 0xE5E5EA);

    CGFloat inset = compact ? 1.0 : kPadding / 2.0;
    _cardRect = CGRectMake(inset, inset, width - 2 * inset, height - 2 * inset);
    CGFloat radius = compact ? 8.0 : MAX(8.0, MIN(14.0, height * 0.10));
    UIBezierPath *card = [UIBezierPath bezierPathWithRoundedRect:_cardRect cornerRadius:radius];
    [bg setFill];
    [card fill];
    card.lineWidth = 1.0;
    [border setStroke];
    [card stroke];

    if (compact) {
        [self drawCompactCard:ctx dark:dark];
    } else if (_collapsed) {
        [self drawCollapsed:ctx width:width height:height dark:dark];
    } else {
        [self drawExpanded:ctx width:width height:height dark:dark];
    }
}

- (void)drawBadge:(NSString *)text rightX:(CGFloat)rightX centerY:(CGFloat)centerY minLeft:(CGFloat)minLeft
        textColor:(UIColor *)textColor bgColor:(UIColor *)bgColor {
    UIFont *font = AZFont(10.0, YES);
    CGFloat tw = AZTextWidth(text, font);
    CGFloat hPad = 6.0, vPad = 2.0;
    CGFloat badgeW = tw + hPad * 2, badgeH = 10.0 + vPad * 2;
    CGFloat left = rightX - badgeW;
    if (left <= minLeft) return;
    [bgColor setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(left, centerY - badgeH / 2, badgeW, badgeH) cornerRadius:4.0] fill];
    AZDrawText(text, left + hPad, AZCenteredBaseline(centerY, font), font, textColor);
}

- (void)drawCompactCard:(CGContextRef)ctx dark:(BOOL)dark {
    BOOL sk = AZCore.isSlovak;
    CGRect c = _cardRect;
    CGFloat padH = 10.0, padV = 7.0;

    // 1. Header: logo left, real discount / min price right
    CGFloat logoH = 11.5;
    CGFloat logoLeft = c.origin.x + padH;
    CGFloat headerTop = c.origin.y + padV;
    [AZHlidacLogo drawInContext:ctx left:logoLeft top:headerTop height:logoH dark:dark];
    CGFloat logoRight = logoLeft + [AZHlidacLogo scaledWidthForHeight:logoH];
    CGFloat headerCenterY = headerTop + logoH / 2.0;
    UIColor *labelColor = AZColor(dark ? 0x8E8E93 : 0x6B7280);

    if (_data.hasData) {
        long long real = [self roundedRealChange];
        NSString *text;
        uint32_t fg, bgARGB;
        if (real >= 1) {
            text = [NSString stringWithFormat:@"%@-%lld %%", sk ? @"Reálna " : @"Reálná ", real];
            fg = kGreen; bgARGB = dark ? 0x1A00A651 : 0xFFE6F6EE;
        } else if (real <= -1) {
            text = [NSString stringWithFormat:@"%@+%lld %%", sk ? @"Zdražené " : @"Zdraženo ", -real];
            fg = kRed; bgARGB = dark ? 0x26EF4444 : 0xFFFEE2E2;
        } else if ([self alzaHasDiscount]) {
            // Alza claims a discount, but in reality there is none (never "-0 %")
            text = sk ? @"Reálna 0 %" : @"Reálná 0 %";
            fg = kOrange; bgARGB = dark ? 0x26F59E0B : 0xFFFEF3C7;
        } else {
            text = sk ? @"Bez zľavy" : @"Bez slevy";
            fg = kNeutral; bgARGB = dark ? 0x269CA3AF : 0xFFF3F4F6;
        }
        [self drawBadge:text rightX:CGRectGetMaxX(c) - padH centerY:headerCenterY minLeft:logoRight + 4.0
              textColor:AZColor(fg) bgColor:AZColorARGB(bgARGB)];
    }

    // 2. Separator + plot area (no X-axis dates)
    CGFloat sepY = headerTop + 15.0;
    CGContextSetStrokeColorWithColor(ctx, AZColor(dark ? 0x2A2A2A : 0xEBEBF0).CGColor);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextMoveToPoint(ctx, c.origin.x + padH, sepY);
    CGContextAddLineToPoint(ctx, CGRectGetMaxX(c) - padH, sepY);
    CGContextStrokePath(ctx);

    CGRect plot = CGRectMake(c.origin.x + padH, headerTop + 20.0, c.size.width - 2 * padH, CGRectGetMaxY(c) - padV - (headerTop + 20.0));
    CGFloat cardH = c.size.height;
    switch (_state) {
        case AZChartStateLoading:
            [self drawCentered:(sk ? @"Načítavam..." : @"Načítám...") in:plot font:AZFont(MAX(8.5, cardH * 0.09), NO) color:labelColor];
            break;
        case AZChartStateEmpty:
        case AZChartStateUnsupportedCountry:
            [self drawCentered:(sk ? @"História nie je k dispozícii" : @"Historie není k dispozici") in:plot font:AZFont(MAX(8.0, cardH * 0.085), NO) color:labelColor];
            break;
        case AZChartStateError:
            [self drawCentered:(sk ? @"Chyba načítania" : @"Chyba načtení") in:plot font:AZFont(MAX(8.0, cardH * 0.085), NO) color:labelColor];
            break;
        case AZChartStateLoaded:
            [self drawChart:ctx plot:plot compact:YES dark:dark];
            break;
    }
}

- (void)drawCollapsed:(CGContextRef)ctx width:(CGFloat)width height:(CGFloat)height dark:(BOOL)dark {
    CGFloat midY = height / 2.0;
    BOOL sk = AZCore.isSlovak;

    CGFloat logoH = 13.5;
    CGFloat logoLeft = kPadding + 4.0;
    [AZHlidacLogo drawInContext:ctx left:logoLeft top:midY - logoH / 2.0 height:logoH dark:dark];
    CGFloat curX = logoLeft + [AZHlidacLogo scaledWidthForHeight:logoH] + 8.0;

    if (_state != AZChartStateUnsupportedCountry && _data) {
        long long real = [self roundedRealChange];
        NSString *prefix = sk ? @"Skutočná zľava: " : @"Skutečná sleva: ";
        NSString *text;
        UIColor *color;
        if (real >= 1) {
            color = AZColor(kGreen);
            text = [NSString stringWithFormat:@"%@-%lld %%", prefix, real];
        } else if (real <= -1) {
            color = AZColor(kRed);
            text = [NSString stringWithFormat:@"%@+%lld %%", sk ? @"Podľa nás zdražené: " : @"Podle nás zdraženo: ", -real];
        } else {
            color = AZColor([self alzaHasDiscount] ? kOrange : kNeutral);
            text = [prefix stringByAppendingString:@"0 %"];
        }
        AZDrawText(text, curX, midY + 4.5, AZFont(13.5, YES), color);
    }

    AZDrawText(@"▲ Graf", width - kPadding - 40.0, midY + 4.0, AZFont(11.0, YES), AZColor(dark ? 0x00A651 : 0x008A43));
}

- (void)drawExpanded:(CGContextRef)ctx width:(CGFloat)width height:(CGFloat)height dark:(BOOL)dark {
    BOOL sk = AZCore.isSlovak;
    UIColor *textNormal = AZColor(dark ? 0xF3F4F6 : 0x1F2937);
    UIColor *subtitle = AZColor(dark ? 0x8E8E93 : 0x6B7280);

    CGFloat headerLeft = kPadding + 4.0;
    CGFloat headerTop = kPadding + 14.0;

    [AZHlidacLogo drawInContext:ctx left:headerLeft top:headerTop - 12.0 height:16.0 dark:dark];
    AZDrawText(sk ? @"▼ Zbaliť" : @"▼ Sbalit", width - kPadding - 45.0, headerTop - 0.5, AZFont(11.0, YES),
               AZColor(dark ? 0x00A651 : 0x008A43));

    CGFloat discountRowY = headerTop + 16.0;
    if (_state == AZChartStateLoaded && _data) {
        long long real = [self roundedRealChange];
        NSString *prefix = real <= -1 ? (sk ? @"Podľa nás zdražené: " : @"Podle nás zdraženo: ")
                                      : (sk ? @"Skutočná zľava: " : @"Skutečná sleva: ");
        UIFont *labelFont = AZFont(12.0, NO);
        AZDrawText(prefix, headerLeft, discountRowY, labelFont, textNormal);
        CGFloat labelW = AZTextWidth(prefix, labelFont);
        NSString *val;
        UIColor *color;
        if (real >= 1) {
            color = AZColor(kGreen);
            val = [NSString stringWithFormat:@"-%lld %%", real];
        } else if (real <= -1) {
            color = AZColor(kRed);
            val = [NSString stringWithFormat:@"+%lld %%", -real];
        } else {
            color = AZColor([self alzaHasDiscount] ? kOrange : kNeutral);
            val = @"0 %";
        }
        AZDrawText(val, headerLeft + labelW, discountRowY, AZFont(13.5, YES), color);
    }

    CGFloat plotTop = headerTop + 28.0;
    CGFloat plotRight = width - kPadding - 4.0;
    CGFloat plotBottom = height - kPadding - 14.0;
    CGRect plot = CGRectMake(headerLeft, plotTop, plotRight - headerLeft, plotBottom - plotTop);
    UIFont *subFont = AZFont(10.0, NO);
    switch (_state) {
        case AZChartStateLoading:
            [self drawCentered:(sk ? @"Načítavam históriu cien z Hlídača shopov..." : @"Načítám historii cen z Hlídače shopů...") in:plot font:subFont color:subtitle];
            break;
        case AZChartStateEmpty:
        case AZChartStateUnsupportedCountry:
            [self drawCentered:(sk ? @"História cien pre tento produkt nie je k dispozícii" : @"Historie cen pro tento produkt není k dispozici") in:plot font:subFont color:subtitle];
            break;
        case AZChartStateError:
            [self drawCentered:(sk ? @"Údaje o histórii cien sa nepodarilo načítať" : @"Data o historii cen se nepodařilo načíst") in:plot font:subFont color:subtitle];
            break;
        case AZChartStateLoaded:
            [self drawChart:ctx plot:plot compact:NO dark:dark];
            break;
    }
}

- (void)drawCentered:(NSString *)text in:(CGRect)r font:(UIFont *)font color:(UIColor *)color {
    CGFloat w = AZTextWidth(text, font);
    AZDrawText(text, CGRectGetMidX(r) - w / 2.0, AZCenteredBaseline(CGRectGetMidY(r), font), font, color);
}

- (void)drawChart:(CGContextRef)ctx plot:(CGRect)plot compact:(BOOL)compact dark:(BOOL)dark {
    NSArray<AZPricePoint *> *points = _data.currentPricePoints;
    NSUInteger count = points.count;
    if (count == 0) return;

    CGFloat left = plot.origin.x, top = plot.origin.y;
    CGFloat right = CGRectGetMaxX(plot), bottom = CGRectGetMaxY(plot);
    CGFloat plotHeight = bottom - top;

    double minPrice = _data.minPrice ? _data.minPrice.doubleValue : points[0].price;
    double maxPrice = _data.maxPrice ? _data.maxPrice.doubleValue : points[0].price;
    NSArray<AZPricePoint *> *orig = _data.originalPricePoints;
    for (AZPricePoint *op in orig) {
        if (op.price > maxPrice) maxPrice = op.price;
        if (op.price < minPrice) minPrice = op.price;
    }
    // Nearly flat history (e.g. 1 539 → 1 540): one centred grid line labelled with the current price
    // instead of axis ticks like "1 539,50 €", and the curve drawn in the middle of the plot.
    double flatSpan = MAX(1.0, maxPrice * 0.01);
    BOOL flat = maxPrice - minPrice < flatSpan;
    if (flat) {
        double center = (maxPrice + minPrice) / 2.0;
        minPrice = center - flatSpan;
        maxPrice = center + flatSpan;
    }

    UIColor *gridColor = AZColor(dark ? 0x2A2A2A : 0xEBEBF0);
    UIColor *labelColor = AZColor(dark ? 0x8E8E93 : 0x6B7280);
    CGFloat labelSize = compact ? 9.0 : 9.5;
    UIFont *labelFont = AZFont(labelSize, NO);

    BOOL singleLine = count < 2 || flat;
    NSString *topLabel = [self formatPrice:singleLine ? points[count - 1].price : maxPrice];
    NSString *btmLabel = [self formatPrice:minPrice];
    CGFloat maxLabelW = singleLine ? AZTextWidth(topLabel, labelFont) : MAX(AZTextWidth(topLabel, labelFont), AZTextWidth(btmLabel, labelFont));
    CGFloat chartRight = right - (maxLabelW + (compact ? 6.0 : 8.0));
    if (chartRight <= left + 40.0) chartRight = right;

    CGContextSetLineWidth(ctx, 1.0);
    CGContextSetStrokeColorWithColor(ctx, gridColor.CGColor);

    if (singleLine) {
        CGFloat midY = (top + bottom) / 2.0;
        CGContextMoveToPoint(ctx, left, midY);
        CGContextAddLineToPoint(ctx, chartRight, midY);
        CGContextStrokePath(ctx);
        AZDrawText(topLabel, right - AZTextWidth(topLabel, labelFont), midY + labelSize * 0.35, labelFont, labelColor);
        if (count < 2) return;
    } else {
        // Horizontal grid lines and labels - compact: 2 lines (min, max), expanded: 3 lines
        int gridLines = compact ? 2 : 3;
        for (int i = 0; i < gridLines; i++) {
            CGFloat y = top + (bottom - top) * i / (gridLines - 1.0);
            CGContextMoveToPoint(ctx, left, y);
            CGContextAddLineToPoint(ctx, chartRight, y);
            CGContextStrokePath(ctx);
            double value = maxPrice - (maxPrice - minPrice) * i / (gridLines - 1.0);
            NSString *label = [self formatPrice:value];
            CGFloat labelY = (i == 0) ? y + labelSize * 0.9 : (i == gridLines - 1 ? y - 2.0 : y + labelSize * 0.35);
            AZDrawText(label, right - AZTextWidth(label, labelFont), labelY, labelFont, labelColor);
        }
    }

    NSTimeInterval minTime = points[0].timestamp;
    NSTimeInterval maxTime = points[count - 1].timestamp;
    if (maxTime <= minTime) maxTime = minTime + 1;

    // Dates on X-axis (omitted in compact mode)
    if (!compact) {
        static NSDateFormatter *df;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            df = [NSDateFormatter new];
            df.dateFormat = @"MM/yy";
        });
        int numDates = (chartRight - left) > 240.0 ? 4 : 3;
        CGFloat dateY = bottom + MAX(8.0, (CGRectGetMaxY(_cardRect) - bottom) * 0.58);
        for (int i = 0; i < numDates; i++) {
            double frac = (double)i / (numDates - 1);
            NSString *dateText = [df stringFromDate:[NSDate dateWithTimeIntervalSince1970:minTime + (maxTime - minTime) * frac]];
            CGFloat dw = AZTextWidth(dateText, labelFont);
            CGFloat dx = (i == 0) ? left : (i == numDates - 1 ? chartRight - dw : left + (chartRight - left) * frac - dw / 2.0);
            AZDrawText(dateText, dx, dateY, labelFont, labelColor);
        }
    }

    // Vertical breathing room so extreme points don't touch edges
    CGFloat yPad = (bottom - top) * (compact ? 0.12 : 0.08);
    CGFloat yTop = top + yPad, yBottom = bottom - yPad, yRange = yBottom - yTop;
    CGFloat (^yFor)(double) = ^CGFloat(double price) { return yBottom - (CGFloat)((price - minPrice) / (maxPrice - minPrice) * yRange); };
    CGFloat (^xFor)(NSTimeInterval) = ^CGFloat(NSTimeInterval t) { return left + (CGFloat)((t - minTime) / (maxTime - minTime) * (chartRight - left)); };

    // Step-line curve & shaded area
    CGMutablePathRef curve = CGPathCreateMutable();
    CGMutablePathRef area = CGPathCreateMutable();
    CGFloat startY = yFor(points[0].price);
    CGPathMoveToPoint(curve, NULL, left, startY);
    CGPathMoveToPoint(area, NULL, left, bottom);
    CGPathAddLineToPoint(area, NULL, left, startY);
    CGFloat prevY = startY;
    for (NSUInteger i = 1; i < count; i++) {
        CGFloat x = xFor(points[i].timestamp);
        CGFloat y = yFor(points[i].price);
        CGPathAddLineToPoint(curve, NULL, x, prevY);
        CGPathAddLineToPoint(curve, NULL, x, y);
        CGPathAddLineToPoint(area, NULL, x, prevY);
        CGPathAddLineToPoint(area, NULL, x, y);
        prevY = y;
    }
    CGPathAddLineToPoint(area, NULL, chartRight, bottom);
    CGPathCloseSubpath(area);

    UIColor *curveColor = AZColor(kGreen);
    CGFloat startAlpha = (compact ? 45.0 : 70.0) / 255.0;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[8] = {0, 0xA6 / 255.0, 0x51 / 255.0, startAlpha, 0, 0xA6 / 255.0, 0x51 / 255.0, 0};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, comps, NULL, 2);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, area);
    CGContextClip(ctx);
    CGContextDrawLinearGradient(ctx, gradient, CGPointMake(0, top), CGPointMake(0, bottom), 0);
    CGContextRestoreGState(ctx);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);

    CGFloat stroke = compact ? MAX(1.5, MIN(2.2, plotHeight * 0.032)) : 2.5;
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, curve);
    CGContextSetStrokeColorWithColor(ctx, curveColor.CGColor);
    CGContextSetLineWidth(ctx, stroke);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
    CGPathRelease(curve);
    CGPathRelease(area);

    // Endpoint circle for latest price
    CGFloat lastY = yFor(points[count - 1].price);
    CGFloat dotR = compact ? MAX(2.0, MIN(3.2, plotHeight * 0.045)) : 3.5;
    CGContextSetFillColorWithColor(ctx, AZColor(dark ? 0x1E1E1E : 0xF7F7F8).CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(chartRight - dotR - 1, lastY - dotR - 1, (dotR + 1) * 2, (dotR + 1) * 2));
    CGContextSetFillColorWithColor(ctx, curveColor.CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(chartRight - dotR, lastY - dotR, dotR * 2, dotR * 2));

    // Original (strikethrough) price, dashed step line with gaps
    if (orig.count >= 2) {
        CGMutablePathRef op = CGPathCreateMutable();
        CGFloat origPrevY = 0;
        BOOL inSegment = NO;
        for (AZPricePoint *pt in orig) {
            CGFloat ox = xFor(pt.timestamp);
            if (isnan(pt.price)) {
                if (inSegment) {
                    CGPathAddLineToPoint(op, NULL, ox, origPrevY);
                    inSegment = NO;
                }
                continue;
            }
            CGFloat oy = yFor(pt.price);
            if (!inSegment) {
                CGPathMoveToPoint(op, NULL, ox, oy);
                inSegment = YES;
            } else {
                CGPathAddLineToPoint(op, NULL, ox, origPrevY);
                CGPathAddLineToPoint(op, NULL, ox, oy);
            }
            origPrevY = oy;
        }
        CGContextSaveGState(ctx);
        CGContextAddPath(ctx, op);
        CGContextSetStrokeColorWithColor(ctx, AZColor(0xEF4444).CGColor);
        CGContextSetLineWidth(ctx, 1.5);
        CGFloat dash[2] = {4.0, 4.0};
        CGContextSetLineDash(ctx, 0, dash, 2);
        CGContextStrokePath(ctx);
        CGContextRestoreGState(ctx);
        CGPathRelease(op);
    }
}

@end
