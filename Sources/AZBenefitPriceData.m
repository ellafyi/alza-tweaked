#import "AZBenefitPriceData.h"
#import "AZCore.h"

static long long AZJavaRound(double value) { return (long long)floor(value + 0.5); }

NSString *AZTierDisplayName(AZTierType tier) {
    switch (tier) {
        case AZTierGold: return @"GOLD";
        case AZTierSilver: return @"SILVER";
        case AZTierIsic: return @"ISIC";
        case AZTierBronze: return @"BRONZE";
        case AZTierB2B: return @"B2B";
        case AZTierBasic: return @"BASIC";
    }
    return @"";
}

NSString *AZTierPgrik(AZTierType tier) {
    switch (tier) {
        case AZTierGold: return @"p_pg4_e6c95";
        case AZTierSilver: return @"p_pg3_36eef";
        case AZTierIsic: return @"p_pg3is1_2b2fc";
        case AZTierBronze: return @"p_pg5_44266";
        case AZTierB2B: return @"p_pg6_6ce49";
        case AZTierBasic: return @"p__26752";
    }
    return @"";
}

NSInteger AZTierOrder(AZTierType tier) { return (NSInteger)tier + 1; }
BOOL AZTierIsReference(AZTierType tier) { return tier == AZTierBasic; }

uint32_t AZTierBgColor(AZTierType tier, BOOL dark) {
    switch (tier) {
        case AZTierGold: return 0xFFFFD500;
        case AZTierSilver: return 0xFFC2C2C2;
        case AZTierIsic: return 0xFF3CBA9C;
        case AZTierBronze: return 0xFFD2822D;
        case AZTierB2B: return 0xFF3A349F;
        case AZTierBasic: return dark ? 0xFF333333 : 0xFFF0F0F0;
    }
    return 0xFF333333;
}

uint32_t AZTierTextColor(AZTierType tier, BOOL dark) {
    switch (tier) {
        case AZTierGold:
        case AZTierSilver: return 0xFF171717;
        case AZTierIsic:
        case AZTierBronze:
        case AZTierB2B: return 0xFFFFFFFF;
        case AZTierBasic: return dark ? 0xFFE5E7EB : 0xFF606060;
    }
    return 0xFFFFFFFF;
}

@implementation AZPromoItem

- (instancetype)initWithPriceType:(NSInteger)priceType name:(NSString *)name coupon:(NSString *)coupon
                     primaryPrice:(NSString *)primaryPrice amount:(double)amount {
    if ((self = [super init])) {
        _priceType = priceType;
        _name = [name copy] ?: @"";
        _discountCouponCode = [coupon copy];
        _primaryPrice = [primaryPrice copy];
        _amount = amount;
        NSString *trimmed = [coupon stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (trimmed.length > 0) _promoType = AZPromoCoupon;
        else if (priceType == 4) _promoType = AZPromoAlzaPlus;
        else if (priceType == 1) _promoType = AZPromoCashback;
        else if (priceType == 2) _promoType = AZPromoTradeIn;
        else _promoType = AZPromoNone;
    }
    return self;
}

@end

@implementation AZTierResult

- (instancetype)initWithTier:(AZTierType)tier rawPrimaryPrice:(NSString *)raw mainAmount:(double)mainAmount
                comparePrice:(NSNumber *)comparePrice comparePriceString:(NSString *)compareStr
                   priceType:(NSInteger)priceType priceGroupType:(NSInteger)priceGroupType hidden:(BOOL)hidden
                      source:(NSString *)source promoPrices:(NSArray<AZPromoItem *> *)promos
                  headerText:(NSString *)headerText {
    if ((self = [super init])) {
        _tier = tier;
        _rawPrimaryPrice = [raw copy];
        _mainAmount = mainAmount;
        _comparePrice = comparePrice;
        _comparePriceString = [compareStr copy];
        _priceType = priceType;
        _priceGroupType = priceGroupType;
        _hidden = hidden;
        _source = [source copy] ?: @"api";
        _promoPrices = [promos copy] ?: @[];
        _headerText = [headerText copy];
        _finalAmount = mainAmount;
    }
    return self;
}

- (AZTierResult *)copyForTier:(AZTierType)tier source:(NSString *)source {
    AZTierResult *r = [[AZTierResult alloc] initWithTier:tier rawPrimaryPrice:_rawPrimaryPrice mainAmount:_mainAmount
                                            comparePrice:_comparePrice comparePriceString:_comparePriceString
                                               priceType:_priceType priceGroupType:_priceGroupType hidden:_hidden
                                                  source:source promoPrices:_promoPrices headerText:_headerText];
    r.finalAmount = _finalAmount;
    r.finalPriceFormatted = _finalPriceFormatted;
    r.selectedPromo = _selectedPromo;
    r.discountPercent = _discountPercent;
    r.discountBase = _discountBase;
    return r;
}

@end

@implementation AZTierGroup

- (instancetype)init {
    if ((self = [super init])) _items = [NSMutableArray array];
    return self;
}

- (double)finalAmount { return _items.count ? _items[0].finalAmount : 0.0; }
- (NSNumber *)discountPercent { return _items.firstObject.discountPercent; }
- (AZPromoItem *)selectedPromo { return _items.firstObject.selectedPromo; }
- (NSString *)finalPriceFormatted { return _items.count ? _items[0].finalPriceFormatted : @""; }

- (NSNumber *)comparePrice {
    for (AZTierResult *tr in _items) {
        if (tr.comparePrice && tr.comparePrice.doubleValue > tr.finalAmount) return tr.comparePrice;
    }
    return nil;
}

- (BOOL)hasBasic {
    for (AZTierResult *tr in _items) if (tr.tier == AZTierBasic) return YES;
    return NO;
}

@end

@implementation AZBenefitPriceData {
    AZTierResult *_tiers[AZTierCount];
}

- (instancetype)initWithCommodityId:(NSString *)commodityId country:(NSString *)country currency:(NSString *)currency {
    if ((self = [super init])) {
        _commodityId = [commodityId copy];
        _country = country.length ? country.uppercaseString : @"CZ";
        _currency = currency.length ? [currency copy] : ([_country isEqualToString:@"SK"] ? @"€" : @"Kč");
    }
    return self;
}

- (void)addTierResult:(AZTierResult *)result {
    if (result && result.tier >= 0 && result.tier < AZTierCount) _tiers[result.tier] = result;
}

- (AZTierResult *)tier:(AZTierType)tier {
    return (tier >= 0 && tier < AZTierCount) ? _tiers[tier] : nil;
}

- (NSArray<AZTierResult *> *)allTiers {
    NSMutableArray *a = [NSMutableArray array];
    for (int i = 0; i < AZTierCount; i++) if (_tiers[i]) [a addObject:_tiers[i]];
    return a;
}

/// Recomputes final prices, selected promos, ISIC cashback correction and discounts according to user promo toggles.
- (void)recomputeWithAlzaPlus:(BOOL)enableAlzaPlus cashback:(BOOL)enableCashback tradeIn:(BOOL)enableTradeIn {
    _hasAnyPromo = _hasAlzaPlusPromo = _hasCashbackPromo = _hasTradeInPromo = NO;
    NSArray<AZTierResult *> *tiers = [self allTiers];

    // 1. Select best candidate price for each tier
    for (AZTierResult *tr in tiers) {
        double candidate = tr.mainAmount;
        AZPromoItem *candidatePromo = nil;
        for (AZPromoItem *p in tr.promoPrices) {
            _hasAnyPromo = YES;
            if (p.promoType == AZPromoAlzaPlus) _hasAlzaPlusPromo = YES;
            if (p.promoType == AZPromoCashback) _hasCashbackPromo = YES;
            if (p.promoType == AZPromoTradeIn) _hasTradeInPromo = YES;

            if (p.promoType == AZPromoAlzaPlus && !enableAlzaPlus) continue;
            if (p.promoType == AZPromoCashback && !enableCashback) continue;
            if (p.promoType == AZPromoTradeIn && !enableTradeIn) continue;

            if (p.amount > 0 && p.amount < candidate) {
                candidate = p.amount;
                candidatePromo = p;
            }
        }
        tr.finalAmount = candidate;
        tr.selectedPromo = candidatePromo;
    }

    // 2. ISIC cashback correction
    AZTierResult *isic = _tiers[AZTierIsic];
    AZTierResult *basic = _tiers[AZTierBasic];
    if (isic && basic
        && isic.selectedPromo && isic.selectedPromo.promoType == AZPromoCashback
        && basic.selectedPromo && basic.selectedPromo.promoType == AZPromoCashback
        && fabs(isic.finalAmount - basic.finalAmount) < 0.01
        && isic.mainAmount < basic.mainAmount) {
        double cashback = basic.mainAmount - basic.finalAmount;
        double raw = isic.mainAmount - cashback;
        if (raw > 0) {
            raw = [_country isEqualToString:@"SK"] ? AZJavaRound(raw * 100.0) / 100.0 : (double)AZJavaRound(raw);
            isic.finalAmount = raw;
        }
    }

    // 3. Discount calculation & formatting for each tier
    _lowestPrice = DBL_MAX;
    _hasLowestPriceTier = NO;
    _maxDiscountPercent = nil;

    for (AZTierResult *tr in tiers) {
        tr.finalPriceFormatted = [self formatPrice:tr.finalAmount];

        double base = 0.0;
        if (tr.comparePrice && tr.comparePrice.doubleValue > tr.finalAmount) {
            base = tr.comparePrice.doubleValue;
        } else if (tr.selectedPromo && tr.mainAmount > tr.finalAmount) {
            base = tr.mainAmount;
        } else if (!AZTierIsReference(tr.tier) && basic && basic.finalAmount > tr.finalAmount) {
            base = basic.finalAmount;
        }

        tr.discountBase = base > 0 ? @(base) : nil;
        if (base > tr.finalAmount && base > 0) {
            double pct = (base - tr.finalAmount) / base * 100.0;
            tr.discountPercent = @(pct);
            if (!_maxDiscountPercent || pct > _maxDiscountPercent.doubleValue) _maxDiscountPercent = @(pct);
        } else {
            tr.discountPercent = nil;
        }

        if (tr.finalAmount > 0 && tr.finalAmount < _lowestPrice) {
            _lowestPrice = tr.finalAmount;
            _lowestPriceTier = tr.tier;
            _hasLowestPriceTier = YES;
        }
    }
    if (_lowestPrice == DBL_MAX) _lowestPrice = 0.0;
}

- (NSString *)formatPrice:(double)price {
    static NSNumberFormatter *czk, *eurInt, *eurDec;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSNumberFormatter *(^make)(NSInteger) = ^NSNumberFormatter *(NSInteger fraction) {
            NSNumberFormatter *f = [NSNumberFormatter new];
            f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            f.numberStyle = NSNumberFormatterDecimalStyle;
            f.usesGroupingSeparator = YES;
            f.groupingSize = 3;
            f.groupingSeparator = @" ";
            f.decimalSeparator = @",";
            f.minimumFractionDigits = fraction;
            f.maximumFractionDigits = fraction;
            f.roundingMode = NSNumberFormatterRoundHalfEven;
            return f;
        };
        czk = make(0);
        eurInt = make(0);
        eurDec = make(2);
    });
    @synchronized (czk) {
        if ([_currency isEqualToString:@"€"] || [_country isEqualToString:@"SK"]) {
            NSNumberFormatter *f = price == floor(price) ? eurInt : eurDec;
            return [[f stringFromNumber:@(price)] stringByAppendingString:@" €"];
        }
        return [[czk stringFromNumber:@(price)] stringByAppendingString:@" Kč"];
    }
}

+ (BOOL)isSamePromo:(AZPromoItem *)p1 as:(AZPromoItem *)p2 {
    if (!p1 && !p2) return YES;
    if (!p1 || !p2) return NO;
    if (p1.promoType != p2.promoType) return NO;
    if (fabs(p1.amount - p2.amount) >= 0.01) return NO;
    return [(p1.discountCouponCode ?: @"") isEqualToString:(p2.discountCouponCode ?: @"")];
}

- (BOOL)areAllPricesEqual {
    NSArray<AZTierResult *> *tiers = [self allTiers];
    if (tiers.count < 2) return NO;
    AZTierResult *first = tiers[0];
    for (NSUInteger i = 1; i < tiers.count; i++) {
        AZTierResult *tr = tiers[i];
        if (fabs(tr.finalAmount - first.finalAmount) >= 0.01) return NO;
        if (![AZBenefitPriceData isSamePromo:tr.selectedPromo as:first.selectedPromo]) return NO;
    }
    return YES;
}

- (BOOL)isAnyTierCheaperThanBasic {
    AZTierResult *basic = _tiers[AZTierBasic];
    if (!basic) return NO;
    for (AZTierResult *tr in [self allTiers]) {
        if (tr.tier != AZTierBasic && tr.finalAmount < basic.finalAmount - 0.01) return YES;
    }
    return NO;
}

/// Sorted by final price then tier order; equal consecutive tiers merged; 3+ tiers matching BASIC become "OSTATNÍ".
- (NSArray<AZTierGroup *> *)groupedDisplayRows {
    NSArray<AZTierResult *> *sorted = [[self allTiers] sortedArrayUsingComparator:^NSComparisonResult(AZTierResult *a, AZTierResult *b) {
        if (a.finalAmount < b.finalAmount) return NSOrderedAscending;
        if (a.finalAmount > b.finalAmount) return NSOrderedDescending;
        return AZTierOrder(a.tier) < AZTierOrder(b.tier) ? NSOrderedAscending
             : (AZTierOrder(a.tier) > AZTierOrder(b.tier) ? NSOrderedDescending : NSOrderedSame);
    }];

    NSMutableArray<AZTierGroup *> *groups = [NSMutableArray array];
    for (AZTierResult *tr in sorted) {
        AZTierGroup *last = groups.lastObject;
        AZTierResult *prev = last.items.firstObject;
        if (prev && fabs(tr.finalAmount - prev.finalAmount) < 0.01 && [AZBenefitPriceData isSamePromo:tr.selectedPromo as:prev.selectedPromo]) {
            [last.items addObject:tr];
        } else {
            AZTierGroup *g = [AZTierGroup new];
            [g.items addObject:tr];
            [groups addObject:g];
        }
    }

    if (_tiers[AZTierBasic]) {
        for (AZTierGroup *g in groups) {
            if (g.hasBasic && g.items.count >= 3) g.isOtherSummary = YES;
        }
    }
    return groups;
}

/// Text produced by "Kopírovat nabídku" (BenefitPricesDialog.copyOfferToClipboard).
- (NSString *)offerTextWithProductName:(NSString *)productName sk:(BOOL)sk {
    NSMutableString *sb = [NSMutableString string];
    if (productName.length) [sb appendFormat:@"%@\n", productName];

    if ([self areAllPricesEqual]) {
        AZTierResult *sample = [self allTiers].firstObject;
        [sb appendFormat:@"• %@%@", sk ? @"Všetky cenníky: " : @"Všechny ceníky: ", sample.finalPriceFormatted];
        if (sample.discountPercent && sample.discountPercent.doubleValue >= 0.5) {
            [sb appendFormat:@" (−%lld %%)", AZJavaRound(sample.discountPercent.doubleValue)];
        }
        [sb appendString:@"\n"];
    } else {
        for (AZTierGroup *group in [self groupedDisplayRows]) {
            [sb appendString:@"• "];
            if (group.isOtherSummary) {
                [sb appendString:sk ? @"OSTATNÉ: " : @"OSTATNÍ: "];
            } else {
                NSMutableArray *names = [NSMutableArray array];
                for (AZTierResult *tr in group.items) [names addObject:AZTierDisplayName(tr.tier)];
                [sb appendFormat:@"%@: ", [names componentsJoinedByString:@", "]];
            }
            [sb appendString:group.finalPriceFormatted ?: @""];
            if (group.discountPercent && group.discountPercent.doubleValue >= 0.5) {
                [sb appendFormat:@" (−%lld %%)", AZJavaRound(group.discountPercent.doubleValue)];
            }
            AZPromoItem *promo = group.selectedPromo;
            if (promo) {
                if (promo.promoType == AZPromoAlzaPlus) [sb appendString:@" [AlzaPlus+]"];
                else if (promo.discountCouponCode) [sb appendFormat:@" [Kód: %@]", promo.discountCouponCode];
                else if (promo.promoType == AZPromoCashback) [sb appendString:@" [Cashback]"];
                else if (promo.promoType == AZPromoTradeIn) [sb appendString:@" [Výkup]"];
            }
            [sb appendString:@"\n"];
        }
    }
    NSString *url = [NSString stringWithFormat:@"https://%@/a-d%@.htm", sk ? @"www.alza.sk" : @"www.alza.cz", _commodityId];
    [sb appendString:[AZCore rewriteUrlToFxAlzaIfEnabled:url]];
    return sb;
}

@end
