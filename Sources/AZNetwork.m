#import "AZNetwork.h"
#import "AZCore.h"

NSString *const AZInternalRequestKey = @"AZInternalRequest";

NSURLSession *AZInternalSession(void) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 8.0;
        cfg.HTTPMaximumConnectionsPerHost = 6;
        session = [NSURLSession sessionWithConfiguration:cfg];
    });
    return session;
}

NSMutableURLRequest *AZInternalRequest(NSURL *url) {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [NSURLProtocol setProperty:@YES forKey:AZInternalRequestKey inRequest:req];
    return req;
}

static NSError *AZError(NSString *message) {
    return [NSError errorWithDomain:@"AlzaTweak" code:-1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static id AZNonNull(id value) { return (value == nil || value == (id)NSNull.null) ? nil : value; }

static NSString *AZString(NSDictionary *d, NSString *key) {
    id v = AZNonNull(d[key]);
    if ([v isKindOfClass:NSString.class]) return v;
    if ([v isKindOfClass:NSNumber.class]) return [v stringValue];
    return nil;
}

static NSNumber *AZNumber(NSDictionary *d, NSString *key) {
    id v = AZNonNull(d[key]);
    if ([v isKindOfClass:NSNumber.class]) return v;
    if ([v isKindOfClass:NSString.class]) {
        NSScanner *s = [NSScanner scannerWithString:v];
        double out;
        if ([s scanDouble:&out] && s.isAtEnd) return @(out);
    }
    return nil;
}

// MARK: - Hlídač shopů

@interface AZCacheEntry : NSObject
@property (nonatomic, strong) id data;
@property (nonatomic) NSTimeInterval timestamp;
@end
@implementation AZCacheEntry
@end

@implementation AZHlidacShopuClient {
    NSCache<NSString *, AZCacheEntry *> *_cache;
}

+ (instancetype)shared {
    static AZHlidacShopuClient *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [self new]; });
    return c;
}

- (instancetype)init {
    if ((self = [super init])) {
        _cache = [NSCache new];
        _cache.countLimit = 50;
    }
    return self;
}

- (void)fetchPriceHistoryForCommodityId:(NSString *)commodityId productName:(NSString *)productName callback:(AZPriceHistoryCallback)callback {
    if (commodityId.length == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{ callback(nil, AZError(@"Neither commodityId nor URL provided")); });
        return;
    }
    NSString *domain = AZCore.detectedDomain;
    NSString *cacheKey = [NSString stringWithFormat:@"%@:%@", domain, commodityId];
    AZCacheEntry *entry = [_cache objectForKey:cacheKey];
    if (entry) {
        AZPriceHistoryData *cached = entry.data;
        // TTL: 1 hour for products with data, 10 minutes for empty/not-found
        NSTimeInterval ttl = cached.hasData ? 3600 : 600;
        if (NSDate.date.timeIntervalSince1970 - entry.timestamp <= ttl) {
            dispatch_async(dispatch_get_main_queue(), ^{ callback(cached, nil); });
            return;
        }
    }

    NSString *target = [AZCore productURLForId:commodityId];
    NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
    [allowed addCharactersInString:@"-._*"]; // java.net.URLEncoder unreserved set
    NSString *apiUrl = [@"https://api.hlidacshopu.cz/v2/detail?url=" stringByAppendingString:
                        [target stringByAddingPercentEncodingWithAllowedCharacters:allowed]];
    NSMutableURLRequest *req = AZInternalRequest([NSURL URLWithString:apiUrl]);
    req.timeoutInterval = 5.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [req setValue:@"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        forHTTPHeaderField:@"User-Agent"];
    AZLog(@"Requesting Hlídač shopů: %@", apiUrl);

    NSCache *cache = _cache;
    [[AZInternalSession() dataTaskWithRequest:req completionHandler:^(NSData *body, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        AZPriceHistoryData *result = nil;
        NSError *failure = error;
        if (!error && status == 404) {
            result = [AZPriceHistoryData emptyWithCommodityId:commodityId productName:productName];
        } else if (!error && status == 200) {
            result = [AZHlidacShopuClient parseResponse:body commodityId:commodityId productName:productName];
        } else if (!error) {
            failure = AZError([NSString stringWithFormat:@"HTTP error code: %ld", (long)status]);
        }
        if (result) {
            AZCacheEntry *e = [AZCacheEntry new];
            e.data = result;
            e.timestamp = NSDate.date.timeIntervalSince1970;
            [cache setObject:e forKey:cacheKey];
            if (result.productName.length) [AZCore setProductName:result.productName forId:commodityId onlyIfEmpty:YES];
        } else {
            AZLog(@"Error fetching Hlídač shopů data: %@", failure);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ callback(result, result ? nil : failure); });
    }] resume];
}

static NSTimeInterval AZParseTimestamp(NSString *x) {
    if (x.length < 19) return -1;
    static NSDateFormatter *fmt;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fmt = [NSDateFormatter new];
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        fmt.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        fmt.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss";
    });
    NSDate *d;
    @synchronized (fmt) { d = [fmt dateFromString:[x substringToIndex:19]]; }
    return d ? d.timeIntervalSince1970 : -1;
}

+ (AZPriceHistoryData *)parseResponse:(NSData *)body commodityId:(NSString *)commodityId productName:(NSString *)defaultName {
    id rootObj = body ? [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL] : nil;
    if (![rootObj isKindOfClass:NSDictionary.class]) {
        AZLog(@"Failed to parse Hlídač shopů JSON");
        return [AZPriceHistoryData emptyWithCommodityId:commodityId productName:defaultName];
    }
    NSDictionary *root = rootObj;
    NSDictionary *metadata = [AZNonNull(root[@"metadata"]) isKindOfClass:NSDictionary.class] ? root[@"metadata"] : nil;
    NSDictionary *dataObj = [AZNonNull(root[@"data"]) isKindOfClass:NSDictionary.class] ? root[@"data"] : nil;

    NSString *name = defaultName;
    NSNumber *realDiscount = nil, *claimedDiscount = nil, *currentMeta = nil, *commonMeta = nil;
    for (NSDictionary *src in @[metadata ?: @{}, dataObj ?: @{}, root]) {
        NSString *srcName = AZString(src, @"name");
        if ((name.length == 0 || [name isEqualToString:defaultName]) && srcName) name = srcName;
        if (!realDiscount) realDiscount = AZNumber(src, @"realDiscount");
        if (!claimedDiscount) claimedDiscount = AZNumber(src, @"claimedDiscount");
        if (!currentMeta && ![src[@"currentPrice"] isKindOfClass:NSArray.class]) currentMeta = AZNumber(src, @"currentPrice");
        if (!commonMeta) commonMeta = AZNumber(src, @"commonPrice") ?: AZNumber(src, @"referencePrice") ?: AZNumber(src, @"minPrice");
    }

    // Normalize fractional percentages from API (e.g. 0.12503 -> 12.503 %).
    // Negative values mean the price went up (e.g. -0.25 -> +25 % increase).
    if (realDiscount && realDiscount.doubleValue != 0 && fabs(realDiscount.doubleValue) <= 1.0) realDiscount = @(realDiscount.doubleValue * 100.0);
    if (claimedDiscount && claimedDiscount.doubleValue > 0 && claimedDiscount.doubleValue <= 1.0) claimedDiscount = @(claimedDiscount.doubleValue * 100.0);

    NSMutableArray<AZPricePoint *> *current = [NSMutableArray array];
    NSMutableArray<AZPricePoint *> *original = [NSMutableArray array];
    double minPrice = DBL_MAX, maxPrice = -DBL_MAX;

    NSArray *curArr = [dataObj[@"currentPrice"] isKindOfClass:NSArray.class] ? dataObj[@"currentPrice"] : nil;
    for (id ptObj in curArr) {
        if (![ptObj isKindOfClass:NSDictionary.class]) continue;
        NSNumber *y = AZNumber(ptObj, @"y");
        if (!y) continue;
        double price = y.doubleValue;
        if (isnan(price) || isinf(price) || price <= 0) continue;
        NSTimeInterval t = AZParseTimestamp(AZString(ptObj, @"x"));
        if (t > 0) {
            [current addObject:[AZPricePoint pointWithTimestamp:t price:price]];
            minPrice = MIN(minPrice, price);
            maxPrice = MAX(maxPrice, price);
        }
    }

    NSArray *origArr = [dataObj[@"originalPrice"] isKindOfClass:NSArray.class] ? dataObj[@"originalPrice"] : nil;
    for (id ptObj in origArr) {
        if (![ptObj isKindOfClass:NSDictionary.class]) continue;
        NSNumber *y = AZNumber(ptObj, @"y");
        NSTimeInterval t = AZParseTimestamp(AZString(ptObj, @"x"));
        if (!y) {
            // No original price on this day: NaN marker so the chart breaks the line instead of bridging the gap.
            if (t > 0) [original addObject:[AZPricePoint pointWithTimestamp:t price:NAN]];
            continue;
        }
        double price = y.doubleValue;
        if (isnan(price) || isinf(price) || price <= 0) continue;
        if (t > 0) {
            [original addObject:[AZPricePoint pointWithTimestamp:t price:price]];
            minPrice = MIN(minPrice, price);
            maxPrice = MAX(maxPrice, price);
        }
    }

    NSSortDescriptor *byTime = [NSSortDescriptor sortDescriptorWithKey:@"timestamp" ascending:YES];
    [current sortUsingDescriptors:@[byTime]];
    [original sortUsingDescriptors:@[byTime]];

    NSNumber *curr = currentMeta ?: (current.count ? @(current.lastObject.price) : nil);
    return [[AZPriceHistoryData alloc] initWithCommodityId:commodityId
                                               productName:name
                                              currentPrice:curr
                                               commonPrice:commonMeta
                                                  minPrice:(minPrice != DBL_MAX ? @(minPrice) : nil)
                                                  maxPrice:(maxPrice != -DBL_MAX ? @(maxPrice) : nil)
                                              realDiscount:realDiscount
                                           claimedDiscount:claimedDiscount
                                        currentPricePoints:current
                                       originalPricePoints:original];
}

@end

// MARK: - Alza benefit prices

@implementation AZBenefitPricesClient {
    NSCache<NSString *, AZCacheEntry *> *_cache;
    NSMutableDictionary<NSString *, NSMutableArray<AZBenefitPricesCallback> *> *_pending;
    dispatch_queue_t _workQueue;
}

+ (instancetype)shared {
    static AZBenefitPricesClient *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [self new]; });
    return c;
}

- (instancetype)init {
    if ((self = [super init])) {
        _cache = [NSCache new];
        _cache.countLimit = 50;
        _pending = [NSMutableDictionary dictionary];
        _workQueue = dispatch_queue_create("az.benefit.work", DISPATCH_QUEUE_CONCURRENT);
    }
    return self;
}

- (void)recompute:(AZBenefitPriceData *)data {
    [data recomputeWithAlzaPlus:AZCore.isAlzaPlusPromosEnabled cashback:AZCore.isCashbackPromosEnabled tradeIn:AZCore.isTradeInPromosEnabled];
}

- (void)fetchBenefitPricesForCommodityId:(NSString *)commodityId country:(NSString *)country callback:(AZBenefitPricesCallback)callback {
    if (commodityId.length == 0 || [commodityId isEqualToString:@"0"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ callback(nil, AZError(@"Invalid commodityId")); });
        return;
    }
    NSString *activeCountry = country.length ? country.uppercaseString : @"CZ";
    NSString *cacheKey = [NSString stringWithFormat:@"%@:%@", activeCountry, commodityId];

    AZCacheEntry *entry = [_cache objectForKey:cacheKey];
    if (entry && NSDate.date.timeIntervalSince1970 - entry.timestamp <= 300) { // 5 minutes TTL
        AZBenefitPriceData *cached = entry.data;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self recompute:cached]; // apply current user toggles
            callback(cached, nil);
        });
        return;
    }

    // Deduplicate in-flight requests
    @synchronized (_pending) {
        NSMutableArray *list = _pending[cacheKey];
        if (list) {
            [list addObject:[callback copy]];
            return;
        }
        _pending[cacheKey] = [NSMutableArray arrayWithObject:[callback copy]];
    }

    dispatch_async(_workQueue, ^{
        NSString *currency = [activeCountry isEqualToString:@"SK"] ? @"€" : @"Kč";
        AZBenefitPriceData *data = [[AZBenefitPriceData alloc] initWithCommodityId:commodityId country:activeCountry currency:currency];
        NSMutableDictionary<NSNumber *, AZTierResult *> *results = [NSMutableDictionary dictionary];

        // Stage 1: Gold, Basic, ISIC, B2B in parallel
        [self fetchTiers:@[@(AZTierGold), @(AZTierBasic), @(AZTierIsic), @(AZTierB2B)]
               commodity:commodityId country:activeCountry into:results timeout:6.0];

        // Late responses (after the wait timeout) may still write into `results`; always access it under its lock.
        AZTierResult *gold, *basic;
        @synchronized (results) {
            gold = results[@(AZTierGold)];
            basic = results[@(AZTierBasic)];
        }
        BOOL matchingGoldBasic = NO;
        if (gold && basic) {
            BOOL priceMatch = fabs(gold.mainAmount - basic.mainAmount) < 0.01;
            BOOL typeMatch = gold.priceType == basic.priceType;
            BOOL compareMatch = (gold.comparePriceString == basic.comparePriceString)
                || [gold.comparePriceString isEqualToString:basic.comparePriceString];
            BOOL promoMatch = [AZBenefitPricesClient promoList:gold.promoPrices equals:basic.promoPrices];
            matchingGoldBasic = priceMatch && typeMatch && compareMatch && promoMatch;
        }

        // Stage 2: Silver & Bronze (infer or fetch)
        if (matchingGoldBasic) {
            AZLog(@"Gold and Basic match for %@ -> inferring Silver and Bronze", commodityId);
            @synchronized (results) {
                results[@(AZTierSilver)] = [gold copyForTier:AZTierSilver source:@"inferred"];
                results[@(AZTierBronze)] = [gold copyForTier:AZTierBronze source:@"inferred"];
            }
        } else {
            [self fetchTiers:@[@(AZTierSilver), @(AZTierBronze)] commodity:commodityId country:activeCountry into:results timeout:5.0];
        }

        @synchronized (results) {
            for (int t = 0; t < AZTierCount; t++) {
                AZTierResult *r = results[@(t)];
                if (r) [data addTierResult:r];
            }
        }

        // The app's own price box is the source of truth; fall back to the BASIC tier if it was not captured.
        AZTierResult *basicTier = [data tier:AZTierBasic];
        AZProductInfo *info = [AZCore productInfoForId:commodityId];
        if (basicTier && info.primaryPriceText.length == 0) {
            [AZCore updateProductId:commodityId
                   primaryPriceText:basicTier.rawPrimaryPrice
                         headerText:basicTier.headerText
                   comparePriceText:basicTier.comparePriceString];
        }

        NSArray<AZBenefitPricesCallback> *callbacks;
        @synchronized (self->_pending) {
            callbacks = self->_pending[cacheKey];
            [self->_pending removeObjectForKey:cacheKey];
        }

        if ([data allTiers].count == 0) {
            NSError *err = AZError(@"No tier could be loaded");
            dispatch_async(dispatch_get_main_queue(), ^{
                for (AZBenefitPricesCallback cb in callbacks) cb(nil, err);
            });
            return;
        }

        AZCacheEntry *e = [AZCacheEntry new];
        e.data = data;
        e.timestamp = NSDate.date.timeIntervalSince1970;
        [self->_cache setObject:e forKey:cacheKey];

        dispatch_async(dispatch_get_main_queue(), ^{
            [self recompute:data];
            for (AZBenefitPricesCallback cb in callbacks) cb(data, nil);
        });
    });
}

- (void)fetchTiers:(NSArray<NSNumber *> *)tiers commodity:(NSString *)commodityId country:(NSString *)country
              into:(NSMutableDictionary<NSNumber *, AZTierResult *> *)results timeout:(NSTimeInterval)timeout {
    dispatch_group_t group = dispatch_group_create();
    for (NSNumber *tierNum in tiers) {
        AZTierType tier = (AZTierType)tierNum.integerValue;
        NSString *url = [NSString stringWithFormat:@"https://webapi.alza.cz/api/commodity/v1/%@/detailPriceInfoV3?country=%@&pgrik=%@&ucik=null",
                         commodityId, country, AZTierPgrik(tier)];
        NSMutableURLRequest *req = AZInternalRequest([NSURL URLWithString:url]);
        req.timeoutInterval = 8.0;
        [req setValue:@"cz.alza.eshop/2026.21.0 (Android)" forHTTPHeaderField:@"User-Agent"];
        [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        dispatch_group_enter(group);
        [[AZInternalSession() dataTaskWithRequest:req completionHandler:^(NSData *body, NSURLResponse *response, NSError *error) {
            NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
            if (!error && status == 200) {
                AZTierResult *r = [AZBenefitPricesClient parseTier:tier body:body commodityId:commodityId];
                if (r) {
                    @synchronized (results) { results[tierNum] = r; }
                }
            } else {
                AZLog(@"Error fetching tier %@ for %@: %@", AZTierDisplayName(tier), commodityId, error ?: @(status));
            }
            dispatch_group_leave(group);
        }] resume];
    }
    dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)));
}

+ (BOOL)promoList:(NSArray<AZPromoItem *> *)l1 equals:(NSArray<AZPromoItem *> *)l2 {
    if (l1.count != l2.count) return NO;
    for (NSUInteger i = 0; i < l1.count; i++) {
        AZPromoItem *p1 = l1[i], *p2 = l2[i];
        if (p1.priceType != p2.priceType) return NO;
        if (fabs(p1.amount - p2.amount) >= 0.01) return NO;
        if (!((p1.discountCouponCode == p2.discountCouponCode) || [p1.discountCouponCode isEqualToString:p2.discountCouponCode])) return NO;
    }
    return YES;
}

+ (AZTierResult *)parseTier:(AZTierType)tier body:(NSData *)body commodityId:(NSString *)commodityId {
    id rootObj = body ? [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL] : nil;
    if (![rootObj isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *root = rootObj;

    NSString *prodName = AZString(root, @"productName") ?: AZString(root, @"name") ?: AZString(root, @"commodityName") ?: AZString(root, @"title");
    if (commodityId.length && prodName.length) [AZCore setProductName:prodName forId:commodityId onlyIfEmpty:YES];

    NSDictionary *tag = [AZNonNull(root[@"mainPriceTag"]) isKindOfClass:NSDictionary.class] ? root[@"mainPriceTag"] : nil;
    if (!tag) return nil;

    NSString *primaryPrice = AZString(tag, @"primaryPrice");
    double mainAmount = AZNumber(tag, @"primaryPriceNoCurrency").doubleValue;
    if (mainAmount <= 0.0 && primaryPrice) mainAmount = [self parseNumericAmount:primaryPrice];

    NSString *compareStr = AZString(tag, @"comparePrice");
    NSNumber *comparePrice = nil;
    if (compareStr.length) {
        double parsed = [self parseNumericAmount:compareStr];
        if (parsed > 0.0) comparePrice = @(parsed);
    }

    NSInteger priceType = AZNumber(tag, @"priceType").integerValue;
    NSInteger priceGroupType = AZNumber(tag, @"priceGroupType").integerValue;
    BOOL hidden = !AZTierIsReference(tier) && priceGroupType == 0 && priceType != 7 && priceType != 12;

    NSMutableArray<AZPromoItem *> *promos = [NSMutableArray array];
    NSArray *promoArr = [AZNonNull(root[@"promoPrices"]) isKindOfClass:NSArray.class] ? root[@"promoPrices"] : nil;
    for (id p in promoArr) {
        if (![p isKindOfClass:NSDictionary.class]) continue;
        NSString *pPrice = AZString(p, @"primaryPrice");
        double pAmount = AZNumber(p, @"primaryPriceNoCurrency").doubleValue;
        if (pAmount <= 0.0 && pPrice) pAmount = [self parseNumericAmount:pPrice];
        if (pAmount > 0.0) {
            [promos addObject:[[AZPromoItem alloc] initWithPriceType:AZNumber(p, @"priceType").integerValue
                                                                name:AZString(p, @"name")
                                                              coupon:AZString(p, @"discountCouponCode")
                                                        primaryPrice:pPrice
                                                              amount:pAmount]];
        }
    }

    return [[AZTierResult alloc] initWithTier:tier rawPrimaryPrice:primaryPrice mainAmount:mainAmount
                                 comparePrice:comparePrice comparePriceString:compareStr
                                    priceType:priceType priceGroupType:priceGroupType hidden:hidden
                                       source:@"api" promoPrices:promos headerText:AZString(tag, @"headerText")];
}

+ (double)parseNumericAmount:(NSString *)str {
    if (!str) return 0.0;
    NSString *clean = [str stringByReplacingOccurrencesOfString:@"\u00A0" withString:@""];
    clean = [clean stringByReplacingOccurrencesOfString:@" " withString:@""];
    clean = [clean stringByReplacingOccurrencesOfString:@",-" withString:@""];
    clean = [clean stringByReplacingOccurrencesOfString:@"Kč" withString:@""];
    clean = [clean stringByReplacingOccurrencesOfString:@"€" withString:@""];
    clean = [clean stringByReplacingOccurrencesOfString:@"," withString:@"."];
    NSMutableString *digits = [NSMutableString string];
    for (NSUInteger i = 0; i < clean.length; i++) {
        unichar c = [clean characterAtIndex:i];
        if ((c >= '0' && c <= '9') || c == '.') [digits appendFormat:@"%C", c];
    }
    if (digits.length == 0) return 0.0;
    NSScanner *s = [NSScanner scannerWithString:digits];
    double out = 0;
    // Java Double.parseDouble throws on e.g. "1.2.3" -> 0.0
    return ([s scanDouble:&out] && s.isAtEnd) ? out : 0.0;
}

@end
