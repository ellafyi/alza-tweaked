#import "AZPriceHistoryData.h"

static const NSTimeInterval kDay = 24.0 * 60.0 * 60.0;

static long long AZJavaRound(double value) { return (long long)floor(value + 0.5); }

@implementation AZPricePoint
+ (instancetype)pointWithTimestamp:(NSTimeInterval)timestamp price:(double)price {
    AZPricePoint *p = [self new];
    p->_timestamp = timestamp;
    p->_price = price;
    return p;
}
@end

@implementation AZDiscountCalculation
+ (instancetype)calcWithDiscount:(NSNumber *)discount reference:(NSNumber *)reference note:(NSString *)note {
    AZDiscountCalculation *c = [self new];
    c->_realDiscountPercent = discount;
    c->_referencePrice = reference;
    c->_methodologyNote = [note copy] ?: @"";
    return c;
}
@end

@implementation AZPriceHistoryData {
    AZDiscountCalculation *_cachedDiscount;
}

- (instancetype)initWithCommodityId:(NSString *)commodityId
                        productName:(NSString *)productName
                       currentPrice:(NSNumber *)currentPrice
                        commonPrice:(NSNumber *)commonPrice
                           minPrice:(NSNumber *)minPrice
                           maxPrice:(NSNumber *)maxPrice
                       realDiscount:(NSNumber *)realDiscount
                    claimedDiscount:(NSNumber *)claimedDiscount
                 currentPricePoints:(NSArray<AZPricePoint *> *)current
                originalPricePoints:(NSArray<AZPricePoint *> *)original {
    if ((self = [super init])) {
        _commodityId = [commodityId copy];
        _productName = [productName copy];
        _currentPrice = currentPrice;
        _commonPrice = commonPrice;
        _minPrice = minPrice;
        _maxPrice = maxPrice;
        _realDiscount = realDiscount;
        _claimedDiscount = claimedDiscount;
        _currentPricePoints = [current copy] ?: @[];
        _originalPricePoints = [original copy] ?: @[];
    }
    return self;
}

+ (instancetype)emptyWithCommodityId:(NSString *)commodityId productName:(NSString *)productName {
    return [[self alloc] initWithCommodityId:commodityId productName:productName currentPrice:nil commonPrice:nil
                                    minPrice:nil maxPrice:nil realDiscount:nil claimedDiscount:nil
                          currentPricePoints:nil originalPricePoints:nil];
}

- (BOOL)hasData { return _currentPricePoints.count > 0; }

- (AZDiscountCalculation *)calculateHlidacShopuDiscount {
    @synchronized (self) {
        if (!_cachedDiscount) _cachedDiscount = [self calculateHlidacShopuDiscountAt:NSDate.date.timeIntervalSince1970];
        return _cachedDiscount;
    }
}

- (double)realPriceChangePercent {
    if (_realDiscount && !isnan(_realDiscount.doubleValue)) return _realDiscount.doubleValue;
    NSNumber *calc = [self calculateHlidacShopuDiscount].realDiscountPercent;
    return calc ? calc.doubleValue : 0.0;
}

/**
 * Calculates real discount according to exact Hlídač shopů methodology:
 * 1. Continuous price decrease <= 180 days: lowest price in 30 days prior to the start of the discount.
 * 2. Continuous progressive decrease (max 180 days back): lowest price in 30 days prior to the first discount.
 * 3. Price moved up OR discount older than 180 days: common price (most frequent over last 90 days).
 */
- (AZDiscountCalculation *)calculateHlidacShopuDiscountAt:(NSTimeInterval)now {
    double realDiscount = _realDiscount.doubleValue;
    // 1. Prefer authoritative realDiscount directly from Hlídač shopů API
    if (_realDiscount && realDiscount > 0) {
        double normalized = realDiscount <= 1.0 ? realDiscount * 100.0 : realDiscount;
        double ref;
        if (_commonPrice && _commonPrice.doubleValue > 0) {
            ref = _commonPrice.doubleValue;
        } else if (_currentPrice && normalized < 100) {
            ref = _currentPrice.doubleValue / (1.0 - normalized / 100.0);
        } else {
            ref = _currentPrice ? _currentPrice.doubleValue : 0.0;
        }
        return [AZDiscountCalculation calcWithDiscount:@(normalized) reference:@(ref) note:@"z Hlídače shopů"];
    }

    NSArray<AZPricePoint *> *points = _currentPricePoints;
    if (points.count < 2) {
        if (_realDiscount && realDiscount >= 0) {
            double normalized = (realDiscount <= 1.0 && realDiscount > 0) ? realDiscount * 100.0 : realDiscount;
            return [AZDiscountCalculation calcWithDiscount:@(normalized) reference:(_commonPrice ?: _currentPrice) note:@"z Hlídače shopů"];
        }
        return [AZDiscountCalculation calcWithDiscount:@0.0 reference:_currentPrice note:@""];
    }

    double curPrice = _currentPrice ? _currentPrice.doubleValue : points.lastObject.price;
    NSInteger n = (NSInteger)points.count;
    NSInteger idx = n - 1;
    while (idx >= 0 && fabs(points[idx].price - curPrice) < 0.01) idx--;

    if (idx < 0) {
        // Price was always identical
        return [AZDiscountCalculation calcWithDiscount:@0.0 reference:@(curPrice) note:@""];
    }

    BOOL priceMovedUp = points[idx].price < curPrice;

    // Souvislé vícenásobné zlevňování (max 180 dní zpět)
    NSTimeInterval maxDiscountWindow = 180.0 * kDay;
    NSInteger firstDropIdx = idx;
    while (firstDropIdx > 0
           && points[firstDropIdx - 1].price > points[firstDropIdx].price
           && (now - points[firstDropIdx].timestamp) <= maxDiscountWindow) {
        firstDropIdx--;
    }

    NSTimeInterval discountStart = (firstDropIdx + 1 < n) ? points[firstDropIdx + 1].timestamp : points[firstDropIdx].timestamp;
    NSTimeInterval discountAge = now - discountStart;

    if (!priceMovedUp && discountAge <= maxDiscountWindow) {
        // Metodika 1 + 2: Nejnižší cena za 30 dní před začátkem slevové akce
        NSTimeInterval thirtyDaysBefore = discountStart - 30.0 * kDay;
        double minBefore = DBL_MAX;
        for (NSInteger i = firstDropIdx; i >= 0; i--) {
            AZPricePoint *pt = points[i];
            if (pt.price < minBefore) minBefore = pt.price;
            if (pt.timestamp < thirtyDaysBefore) break;
        }

        if (minBefore != DBL_MAX && minBefore > curPrice) {
            double discount = AZJavaRound(((minBefore - curPrice) / minBefore) * 1000.0) / 10.0;
            return [AZDiscountCalculation calcWithDiscount:@(discount) reference:@(minBefore) note:@"podle nejnižší ceny za 30 dní před slevou"];
        }

        // Metodika 2b: Kolísavá cena – referenční cena Hlídače shopů nebo běžná cena za 90 dní
        if (_commonPrice && _commonPrice.doubleValue > curPrice) {
            double common = _commonPrice.doubleValue;
            double discount = AZJavaRound(((common - curPrice) / common) * 1000.0) / 10.0;
            return [AZDiscountCalculation calcWithDiscount:@(discount) reference:_commonPrice note:@"podle referenční ceny Hlídače shopů"];
        }

        double common90 = [self.class commonPriceIn:points end:now window:90.0 * kDay fallback:curPrice];
        if (common90 > curPrice) {
            double discount = AZJavaRound(((common90 - curPrice) / common90) * 1000.0) / 10.0;
            return [AZDiscountCalculation calcWithDiscount:@(discount) reference:@(common90) note:@"podle běžné ceny za posledních 90 dní"];
        }

        return [AZDiscountCalculation calcWithDiscount:@0.0
                                             reference:@(minBefore != DBL_MAX ? minBefore : curPrice)
                                                  note:@"podle nejnižší ceny za 30 dní před slevou"];
    }

    // Metodika 3: Tržní korekce (sleva starší 180 dní nebo pohyb ceny nahoru)
    double commonCalc = [self.class commonPriceIn:points end:now window:90.0 * kDay fallback:curPrice];
    if (_commonPrice && _commonPrice.doubleValue > 0) commonCalc = _commonPrice.doubleValue;
    if (commonCalc > curPrice) {
        double discount = AZJavaRound(((commonCalc - curPrice) / commonCalc) * 1000.0) / 10.0;
        return [AZDiscountCalculation calcWithDiscount:@(discount) reference:@(commonCalc) note:@"podle běžné ceny za posledních 90 dní"];
    }
    return [AZDiscountCalculation calcWithDiscount:@0.0 reference:@(commonCalc) note:@"podle běžné ceny za posledních 90 dní"];
}

/// Most frequent price (by duration) within [end - window, end].
+ (double)commonPriceIn:(NSArray<AZPricePoint *> *)points end:(NSTimeInterval)endTime window:(NSTimeInterval)window fallback:(double)fallback {
    if (points.count == 0) return fallback;
    NSTimeInterval startTime = endTime - window;
    NSMutableDictionary<NSNumber *, NSNumber *> *durations = [NSMutableDictionary dictionary];
    NSMutableArray<NSNumber *> *order = [NSMutableArray array];
    NSTimeInterval lastTime = endTime;
    for (NSInteger i = (NSInteger)points.count - 1; i >= 0; i--) {
        AZPricePoint *pt = points[i];
        NSTimeInterval segStart = MAX(pt.timestamp, startTime);
        NSTimeInterval duration = lastTime - segStart;
        if (duration > 0) {
            NSNumber *key = @(pt.price);
            if (!durations[key]) [order addObject:key];
            durations[key] = @(durations[key].doubleValue + duration);
        }
        lastTime = segStart;
        if (pt.timestamp <= startTime) break;
    }
    double common = fallback;
    double maxDur = -1;
    for (NSNumber *key in order) {
        double d = durations[key].doubleValue;
        if (d > maxDur) {
            maxDur = d;
            common = key.doubleValue;
        }
    }
    return common;
}

@end
