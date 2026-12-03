// Off-device tests for the Foundation-only logic (link rewriting, Hlídač discount methodology,
// benefit tier math, API parsing, traffic detection, HomeCredit stripping).
// Run with Tests/run.sh (GNUstep + libobjc2 in Docker).

#import <Foundation/Foundation.h>
#import "AZCore.h"
#import "AZNetwork.h"
#import "AZURLProtocol.h"
#import "AZProductSignals.h"
#import "AZPriceRowScan.h"

@interface AZURLProtocol (Testing)
+ (NSData *)processPriceInfo:(NSData *)data url:(NSURL *)url;
+ (NSHTTPURLResponse *)response:(NSHTTPURLResponse *)response forDecodedLength:(NSUInteger)length;
@end

static int gChecks, gFailures;
#define CHECK(cond, ...)                                                                          \
    do {                                                                                          \
        gChecks++;                                                                                \
        if (!(cond)) {                                                                            \
            gFailures++;                                                                          \
            fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__,                               \
                    [[NSString stringWithFormat:__VA_ARGS__] UTF8String]);                        \
        }                                                                                         \
    } while (0)
#define CHECK_STR(actual, expected)                                                               \
    do {                                                                                          \
        NSString *a_ = (actual), *e_ = (expected);                                                \
        CHECK((a_ == e_) || [a_ isEqual:e_], @"expected \"%@\"\n          got \"%@\"", e_, a_);    \
    } while (0)
#define CHECK_NEAR(actual, expected, eps)                                                         \
    do {                                                                                          \
        double a_ = (actual), e_ = (expected);                                                    \
        CHECK(fabs(a_ - e_) <= (eps), @"expected %f got %f", e_, a_);                            \
    } while (0)

// Records product signals emitted by AZURLProtocol (the real implementation lives in the UIKit tracker).
static NSMutableArray<NSString *> *gSignals;
void AZNoteProductRequest(NSString *commodityId, BOOL strong) {
    [gSignals addObject:[NSString stringWithFormat:@"%@:%@", commodityId, strong ? @"strong" : @"weak"]];
}

static NSString *gFixtures;
static NSData *Fixture(NSString *name) {
    NSData *d = [NSData dataWithContentsOfFile:[gFixtures stringByAppendingPathComponent:name]];
    if (!d) {
        fprintf(stderr, "missing fixture %s\n", name.UTF8String);
        exit(2);
    }
    return d;
}

static const NSTimeInterval kDay = 86400;
static const NSTimeInterval kNow = 1800000000;

static AZPriceHistoryData *History(NSArray<NSArray<NSNumber *> *> *daysAgoAndPrice, NSNumber *realDiscount, NSNumber *common) {
    NSMutableArray *pts = [NSMutableArray array];
    for (NSArray<NSNumber *> *p in daysAgoAndPrice) {
        [pts addObject:[AZPricePoint pointWithTimestamp:kNow - p[0].doubleValue * kDay price:p[1].doubleValue]];
    }
    return [[AZPriceHistoryData alloc] initWithCommodityId:@"1" productName:nil currentPrice:nil commonPrice:common
                                                  minPrice:nil maxPrice:nil realDiscount:realDiscount claimedDiscount:nil
                                        currentPricePoints:pts originalPricePoints:nil];
}

static AZTierResult *Tier(AZTierType t, double main, NSArray<AZPromoItem *> *promos) {
    return [[AZTierResult alloc] initWithTier:t rawPrimaryPrice:nil mainAmount:main comparePrice:nil comparePriceString:nil
                                    priceType:0 priceGroupType:0 hidden:NO source:@"api" promoPrices:promos headerText:nil];
}

static AZPromoItem *Promo(NSInteger priceType, double amount, NSString *coupon) {
    return [[AZPromoItem alloc] initWithPriceType:priceType name:@"promo" coupon:coupon primaryPrice:nil amount:amount];
}

static void TestSharedLinks(void) {
    [AZCore setFxAlzaLinksEnabled:YES];
    [AZCore setCleanSharedLinksEnabled:YES];

    NSString *cz = @"Odesláno z aplikace Alza: iPhone 16 128GB černá https://www.alza.cz/iphone-16-128gb-cerna-d12541617.htm. "
                   @"A s členstvím AlzaPlus+ ti to doručí zdarma až domů.";
    NSString *expected = @"iPhone 16 128GB černá https://fxalza.cz/iphone-16-128gb-cerna-d12541617.htm";
    CHECK_STR([AZCore processSharedText:cz], expected);
    CHECK_STR([AZCore processSharedText:expected], expected); // pasteboard + share hooks may both run

    NSString *sk = @"Odoslané z aplikácie Alza: Test https://www.alza.sk/test-d123456.htm. A s členstvom AlzaPlus+ ti to doručíme zadarmo.";
    CHECK_STR([AZCore processSharedText:sk], @"Test https://sk.fxalza.cz/test-d123456.htm");

    // fxalza.cz only renders product pages
    CHECK_STR([AZCore rewriteUrlToFxAlzaIfEnabled:@"https://www.alza.cz/mobily/18843445.htm"], @"https://www.alza.cz/mobily/18843445.htm");
    CHECK_STR([AZCore rewriteUrlToFxAlzaIfEnabled:@"https://www.alza.cz/a-d123.html"], @"https://www.alza.cz/a-d123.html");
    CHECK_STR([AZCore rewriteUrlToFxAlzaIfEnabled:@"see https://m.alza.cz/search.htm?dq=7927612 now"], @"see https://fxalza.cz/search.htm?dq=7927612 now");
    CHECK_STR([AZCore rewriteUrlToFxAlzaIfEnabled:@"https://www.alza.cz/x-d1.htm#reviews"], @"https://fxalza.cz/x-d1.htm#reviews");

    [AZCore setFxAlzaLinksEnabled:NO];
    CHECK_STR([AZCore processSharedText:cz], @"iPhone 16 128GB černá https://www.alza.cz/iphone-16-128gb-cerna-d12541617.htm");
    [AZCore setCleanSharedLinksEnabled:NO];
    CHECK_STR([AZCore processSharedText:cz], cz);
    [AZCore setFxAlzaLinksEnabled:YES];
    [AZCore setCleanSharedLinksEnabled:YES];
}

static void TestMarketDetection(void) {
    [AZCore noteMarketFromAlzaURL:[NSURL URLWithString:@"https://webapi.alza.cz/api/x?country=SK"]];
    CHECK(AZCore.isSlovak, @"country=SK should select Slovakia");
    CHECK_STR(AZCore.detectedCurrency, @"€");
    CHECK_STR([AZCore productURLForId:@"42"], @"https://www.alza.sk/a-d42.htm");
    [AZCore noteMarketFromPriceText:@"20 990,-"];
    CHECK(!AZCore.isSlovak, @"CZK price format should select Czechia");
    [AZCore noteMarketFromAlzaURL:[NSURL URLWithString:@"https://www.alza.sk/"]];
    CHECK(AZCore.isSlovak, @"alza.sk host should select Slovakia");
    [AZCore noteMarketFromAlzaURL:[NSURL URLWithString:@"https://webapi.alza.cz/api/x?country=HU"]];
    CHECK(!AZCore.isCountrySupported, @"HU is not covered by Hlídač shopů");
    [AZCore noteMarketFromAlzaURL:[NSURL URLWithString:@"https://webapi.alza.cz/api/x?country=CZ"]];
    CHECK(AZCore.isCountrySupported && !AZCore.isSlovak, @"country=CZ should restore Czechia");
}

static void TestDiscountMethodology(void) {
    // Authoritative realDiscount from the API wins
    AZDiscountCalculation *c = [History(@[@[@100, @1000], @[@10, @800]], @12.5, @1000) calculateHlidacShopuDiscountAt:kNow];
    CHECK_NEAR(c.realDiscountPercent.doubleValue, 12.5, 1e-9);
    CHECK_NEAR(c.referencePrice.doubleValue, 1000, 1e-9);

    // Single drop: lowest price in the 30 days before the discount
    c = [History(@[@[@100, @1000], @[@10, @800]], nil, nil) calculateHlidacShopuDiscountAt:kNow];
    CHECK_NEAR(c.realDiscountPercent.doubleValue, 20.0, 1e-9);
    CHECK_NEAR(c.referencePrice.doubleValue, 1000, 1e-9);
    CHECK_STR(c.methodologyNote, @"podle nejnižší ceny za 30 dní před slevou");

    // Progressive discount: reference is before the first drop of the series
    c = [History(@[@[@100, @1000], @[@20, @900], @[@10, @800]], nil, nil) calculateHlidacShopuDiscountAt:kNow];
    CHECK_NEAR(c.realDiscountPercent.doubleValue, 20.0, 1e-9);

    // Short dip before the "discount" means no real discount (raised then lowered)
    c = [History(@[@[@100, @800], @[@25, @1000], @[@5, @800]], nil, nil) calculateHlidacShopuDiscountAt:kNow];
    CHECK_NEAR(c.realDiscountPercent.doubleValue, 0.0, 1e-9);

    // Price moved up: market correction against the most frequent 90-day price
    c = [History(@[@[@100, @800], @[@5, @1000]], nil, nil) calculateHlidacShopuDiscountAt:kNow];
    CHECK_NEAR(c.realDiscountPercent.doubleValue, 0.0, 1e-9);
    CHECK_NEAR(c.referencePrice.doubleValue, 800, 1e-9);
    CHECK_STR(c.methodologyNote, @"podle běžné ceny za posledních 90 dní");

    // Discount older than 180 days: common 90-day price is the current one
    c = [History(@[@[@400, @1000], @[@200, @700]], nil, nil) calculateHlidacShopuDiscountAt:kNow];
    CHECK_NEAR(c.realDiscountPercent.doubleValue, 0.0, 1e-9);

    // Constant price
    c = [History(@[@[@100, @500], @[@50, @500]], nil, nil) calculateHlidacShopuDiscountAt:kNow];
    CHECK_NEAR(c.realDiscountPercent.doubleValue, 0.0, 1e-9);
}

static void TestHlidacParsing(void) {
    AZPriceHistoryData *d = [AZHlidacShopuClient parseResponse:Fixture(@"hlidac_12541617.json") commodityId:@"12541617" productName:nil];
    CHECK(d.hasData, @"fixture has history");
    CHECK_STR(d.productName, @"Mobilní telefon iPhone 16 128GB černá");
    CHECK_NEAR(d.currentPrice.doubleValue, 20990, 1e-9);
    CHECK_NEAR(d.commonPrice.doubleValue, 22990, 1e-9);
    CHECK_NEAR(d.realDiscount.doubleValue, 8.699434536755112, 1e-9); // fraction normalised to percent
    CHECK(d.currentPricePoints.count == 363, @"current points without the 2 null days %lu", (unsigned long)d.currentPricePoints.count);
    CHECK(d.originalPricePoints.count == 365, @"original points incl. gap markers %lu", (unsigned long)d.originalPricePoints.count);
    NSUInteger gaps = 0;
    for (AZPricePoint *p in d.originalPricePoints) gaps += isnan(p.price) ? 1 : 0;
    CHECK(gaps == 271, @"gap markers %lu", (unsigned long)gaps);
    BOOL sorted = YES;
    for (NSUInteger i = 1; i < d.currentPricePoints.count; i++) {
        sorted &= d.currentPricePoints[i - 1].timestamp <= d.currentPricePoints[i].timestamp;
    }
    CHECK(sorted, @"points sorted chronologically");
    CHECK_NEAR(d.minPrice.doubleValue, 17490, 1e-9);
    CHECK_NEAR(d.maxPrice.doubleValue, 22990, 1e-9);
    CHECK(AZRound([d calculateHlidacShopuDiscount].realDiscountPercent.doubleValue) == 9, @"rounded real discount");

    AZPriceHistoryData *bad = [AZHlidacShopuClient parseResponse:[@"<html>" dataUsingEncoding:NSUTF8StringEncoding] commodityId:@"1" productName:@"X"];
    CHECK(!bad.hasData && [bad.productName isEqualToString:@"X"], @"garbage yields empty history");
}

static void TestRealPriceChange(void) {
    // Hlídač shopů reports price increases as negative fractions (upstream v1.10.0)
    NSData *json = [@"{\"metadata\":{\"realDiscount\":-0.25},\"data\":{\"currentPrice\":[{\"x\":\"2026-01-01T00:00:00\",\"y\":100}]}}"
                    dataUsingEncoding:NSUTF8StringEncoding];
    AZPriceHistoryData *up = [AZHlidacShopuClient parseResponse:json commodityId:@"1" productName:nil];
    CHECK_NEAR(up.realDiscount.doubleValue, -25.0, 1e-9);
    CHECK_NEAR([up realPriceChangePercent], -25.0, 1e-9);

    // API value wins; without it the own methodology is used
    CHECK_NEAR([History(@[@[@100, @1000], @[@10, @800]], @12.5, @1000) realPriceChangePercent], 12.5, 1e-9);
    CHECK_NEAR([History(@[@[@100, @1000], @[@10, @800]], nil, nil) realPriceChangePercent], 20.0, 1e-9);
    CHECK_NEAR([History(@[@[@100, @500], @[@50, @500]], nil, nil) realPriceChangePercent], 0.0, 1e-9);
}

static void TestRemoteConfigFilter(void) {
    [AZCore setChristmasSplashSkipped:NO];
    CHECK([AZCore filterRemoteConfigBool:YES forKey:@"isChristmasModeEnabled"], @"splash kept by default");
    CHECK(AZCore.isChristmasModeActive, @"seasonal mode remembered");
    [AZCore setChristmasSplashSkipped:YES];
    CHECK(![AZCore filterRemoteConfigBool:YES forKey:@"isChristmasModeEnabled"], @"splash skipped");
    CHECK(![AZCore filterRemoteConfigBool:NO forKey:@"isChristmasModeEnabled"], @"no splash outside the season");
    CHECK(!AZCore.isChristmasModeActive, @"setting hidden outside the season");
    [AZCore setChristmasSplashSkipped:NO];

    [AZCore setAlzeeHidden:NO];
    CHECK(![AZCore filterRemoteConfigBool:NO forKey:@"isMagicButtonHideEnabled"], @"Alza's flag kept");
    [AZCore setAlzeeHidden:YES];
    CHECK([AZCore filterRemoteConfigBool:NO forKey:@"isMagicButtonHideEnabled"], @"hiding needs the flag on");
    CHECK(![AZCore filterRemoteConfigBool:NO forKey:@"isSomethingElse"], @"other flags untouched");
    [AZCore setAlzeeHidden:NO];
}

static void TestReferralSettings(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSArray *candidates = @[d];
    [d removeObjectForKey:@"productDetailReferralShare"];
    [d removeObjectForKey:@"productDetailReferralShare.doNotAskAgain"];
    CHECK([AZCore referralShareDialogShownInDefaults:candidates] == nil, @"no stored choice: switch hidden");
    CHECK(![AZCore setReferralShareDialogShown:YES inDefaults:candidates], @"nothing to write without a stored choice");

    // multiplatform-settings serialization layout
    [d setBool:YES forKey:@"productDetailReferralShare.doNotAskAgain"];
    CHECK([[AZCore referralShareDialogShownInDefaults:candidates] isEqual:@NO], @"'Příště se neptat' hides the dialog");
    CHECK([AZCore setReferralShareDialogShown:YES inDefaults:candidates], @"flat write");
    CHECK(![d boolForKey:@"productDetailReferralShare.doNotAskAgain"], @"flat value turned back on");
    [d removeObjectForKey:@"productDetailReferralShare.doNotAskAgain"];

    // JSON string layout keeps the other field
    [d setObject:@"{\"includeReferralCode\":true,\"doNotAskAgain\":true}" forKey:@"productDetailReferralShare"];
    CHECK([[AZCore referralShareDialogShownInDefaults:candidates] isEqual:@NO], @"JSON choice read");
    CHECK([AZCore setReferralShareDialogShown:YES inDefaults:candidates], @"JSON write");
    NSString *stored = [d objectForKey:@"productDetailReferralShare"];
    NSDictionary *json = [stored isKindOfClass:NSString.class]
        ? [NSJSONSerialization JSONObjectWithData:[stored dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL] : nil;
    CHECK([json[@"doNotAskAgain"] isEqual:@NO] && [json[@"includeReferralCode"] isEqual:@YES], @"JSON rewritten as string: %@", stored);
    [d removeObjectForKey:@"productDetailReferralShare"];
}

static void TestReferralPreview(void) {
    [AZCore setFxAlzaLinksEnabled:YES];
    [AZCore setCleanSharedLinksEnabled:YES];
    NSString *preview = @"Odesláno z aplikace Alza:\nhttps://www.alza.cz/iphone-16-d12541617.htm\nA s členstvím AlzaPlus+ ušetříš s kódem ABC.";
    CHECK_STR([AZCore processReferralPreviewText:preview],
              @"https://fxalza.cz/iphone-16-d12541617.htm\nA s členstvím AlzaPlus+ ušetříš s kódem ABC.");
    [AZCore setCleanSharedLinksEnabled:NO];
    CHECK_STR([AZCore processReferralPreviewText:preview],
              @"Odesláno z aplikace Alza:\nhttps://fxalza.cz/iphone-16-d12541617.htm\nA s členstvím AlzaPlus+ ušetříš s kódem ABC.");
    [AZCore setCleanSharedLinksEnabled:YES];
}

static AZBenefitPriceData *FixtureTiers(void) {
    AZBenefitPriceData *data = [[AZBenefitPriceData alloc] initWithCommodityId:@"12541617" country:@"CZ" currency:nil];
    NSDictionary *files = @{@(AZTierGold): @"gold", @(AZTierSilver): @"silver", @(AZTierIsic): @"isic",
                            @(AZTierBronze): @"bronze", @(AZTierB2B): @"b2b", @(AZTierBasic): @"basic"};
    for (NSNumber *t in files) {
        NSString *name = [NSString stringWithFormat:@"alza_12541617_%@.json", files[t]];
        [data addTierResult:[AZBenefitPricesClient parseTier:t.integerValue body:Fixture(name) commodityId:nil]];
    }
    [data recomputeWithAlzaPlus:YES cashback:YES tradeIn:YES];
    return data;
}

static void TestTierParsing(void) {
    AZTierResult *gold = [AZBenefitPricesClient parseTier:AZTierGold body:Fixture(@"alza_12541617_gold.json") commodityId:nil];
    CHECK_NEAR(gold.mainAmount, 20990, 1e-9);
    CHECK_NEAR(gold.comparePrice.doubleValue, 22990, 1e-9);
    CHECK_STR(gold.comparePriceString, @"22\u00A0990,-");
    CHECK_STR(gold.headerText, @"Zlevněno -8\u00A0%");
    CHECK(gold.priceType == 4 && gold.priceGroupType == 0 && gold.hidden && gold.promoPrices.count == 0, @"gold tag fields");
    CHECK(![AZBenefitPricesClient parseTier:AZTierGold body:[@"{}" dataUsingEncoding:NSUTF8StringEncoding] commodityId:nil],
          @"no mainPriceTag -> no tier");

    CHECK_NEAR([AZBenefitPricesClient parseNumericAmount:@"20 990,-"], 20990, 1e-9);
    CHECK_NEAR([AZBenefitPricesClient parseNumericAmount:@"1\u00A0234,56 €"], 1234.56, 1e-9);
    CHECK_NEAR([AZBenefitPricesClient parseNumericAmount:@"zdarma"], 0, 1e-9);

    AZBenefitPriceData *data = FixtureTiers();
    CHECK(data.areAllPricesEqual && !data.isAnyTierCheaperThanBasic, @"all fixture tiers share one price");
    NSArray<AZTierGroup *> *groups = data.groupedDisplayRows;
    CHECK(groups.count == 1 && groups[0].items.count == 6 && groups[0].isOtherSummary, @"one OSTATNÍ group");
    CHECK_STR(groups[0].finalPriceFormatted, @"20 990 Kč");
    CHECK_NEAR(groups[0].discountPercent.doubleValue, 2000.0 / 22990.0 * 100.0, 1e-9);

    [AZCore setFxAlzaLinksEnabled:YES];
    CHECK_STR([data offerTextWithProductName:@"iPhone 16" sk:NO],
              @"iPhone 16\n• Všechny ceníky: 20 990 Kč (−9 %)\nhttps://fxalza.cz/a-d12541617.htm");
}

static void TestTierMath(void) {
    AZBenefitPriceData *d = [[AZBenefitPriceData alloc] initWithCommodityId:@"7" country:@"CZ" currency:nil];
    [d addTierResult:Tier(AZTierBasic, 1000, @[Promo(1, 800, nil)])];
    [d addTierResult:Tier(AZTierIsic, 950, @[Promo(1, 800, nil)])];
    [d addTierResult:Tier(AZTierGold, 1000, @[Promo(4, 700, nil)])];
    [d addTierResult:Tier(AZTierSilver, 1000, @[Promo(1, 800, nil)])];
    [d addTierResult:Tier(AZTierBronze, 1000, @[Promo(1, 800, nil)])];
    [d addTierResult:Tier(AZTierB2B, 990, @[Promo(0, 600, @"SLEVA10")])];

    [d recomputeWithAlzaPlus:YES cashback:YES tradeIn:YES];
    // ISIC cashback correction: ISIC base price minus the BASIC cashback amount
    CHECK_NEAR([d tier:AZTierIsic].finalAmount, 750, 1e-9);
    CHECK([d tier:AZTierB2B].selectedPromo.promoType == AZPromoCoupon, @"coupon promo type");
    CHECK(d.hasLowestPriceTier && d.lowestPriceTier == AZTierB2B && d.lowestPrice == 600, @"lowest is B2B coupon");
    CHECK(d.hasAlzaPlusPromo && d.hasCashbackPromo && !d.hasTradeInPromo, @"promo flags");

    NSArray<AZTierGroup *> *g = d.groupedDisplayRows;
    CHECK(g.count == 4, @"groups %lu", (unsigned long)g.count);
    CHECK(g[0].items[0].tier == AZTierB2B && g[1].items[0].tier == AZTierGold && g[2].items[0].tier == AZTierIsic, @"sorted by final price");
    CHECK(g[3].items.count == 3 && g[3].isOtherSummary && g[3].hasBasic, @"Silver/Bronze/Basic merged into OSTATNÍ");
    CHECK_NEAR(g[1].discountPercent.doubleValue, 30.0, 1e-9); // AlzaPlus 700 vs main 1000

    [d recomputeWithAlzaPlus:NO cashback:YES tradeIn:YES];
    CHECK_NEAR([d tier:AZTierGold].finalAmount, 1000, 1e-9);
    CHECK([d tier:AZTierGold].selectedPromo == nil, @"AlzaPlus filtered out");
    CHECK(d.hasAlzaPlusPromo, @"filter keeps the chip visible");

    NSString *offer = [d offerTextWithProductName:nil sk:NO];
    CHECK([offer hasPrefix:@"• B2B: 600 Kč (−39 %) [Kód: SLEVA10]\n• ISIC: 750 Kč (−21 %) [Cashback]\n"], @"offer text:\n%@", offer);

    AZBenefitPriceData *sk = [[AZBenefitPriceData alloc] initWithCommodityId:@"1" country:@"SK" currency:nil];
    CHECK_STR([sk formatPrice:1234.56], @"1 234,56 €");
    CHECK_STR([sk formatPrice:999], @"999 €");
    CHECK_STR([d formatPrice:20990.4], @"20 990 Kč");
}

static void TestTrafficDetection(void) {
    NSURL *detail = [NSURL URLWithString:@"https://webapi.alza.cz/api/commodity/v1/12541617/detailPriceInfoV3?country=CZ&pgrik=x&ucik=null"];
    CHECK_STR([AZURLProtocol detailCommodityIdFromURL:detail], @"12541617");
    NSURL *legacy = [NSURL URLWithString:@"https://www.alza.sk/api/legacy/catalog/v14/product/13399273?country=SK&pgrik=p__26752&ucik=u__401f1&electronicContentOnly=False"];
    CHECK_STR([AZURLProtocol detailCommodityIdFromURL:legacy], @"13399273");
    NSURL *commodity = [NSURL URLWithString:@"https://webapi.alza.cz/api/commodity/v1/13399273?country=SK&pgrik=p__26752&ucik=u__401f1"];
    CHECK_STR([AZURLProtocol detailCommodityIdFromURL:commodity], @"13399273");
    for (NSString *other in @[@"https://www.alza.cz/api/legacy/catalog/v14/external/product/8010703",
                              @"https://webapi.alza.cz/api/commodity/v1/13399273/gallery",
                              @"https://webapi.alza.cz/api/commodity/v2/13399273/buyActions"]) {
        CHECK([AZURLProtocol detailCommodityIdFromURL:[NSURL URLWithString:other]] == nil, @"%@ is not the product detail", other);
    }
    CHECK_STR([AZURLProtocol weakCommodityIdFromURL:[NSURL URLWithString:@"https://webapi.alza.cz/api/catalog/v2/product/7927612/reviews"]], @"7927612");
    CHECK_STR([AZURLProtocol weakCommodityIdFromURL:[NSURL URLWithString:@"https://www.alza.cz/iphone-15-d7927612.htm"]], @"7927612");
    CHECK_STR([AZURLProtocol weakCommodityIdFromURL:[NSURL URLWithString:@"https://webapi.alza.cz/api/basket?productId=123456"]], @"123456");
    CHECK([AZURLProtocol weakCommodityIdFromURL:[NSURL URLWithString:@"https://webapi.alza.cz/api/users/123456/orders"]] == nil, @"unrelated ids ignored");

    CHECK([AZURLProtocol isAlzaHost:@"webapi.alza.cz"] && [AZURLProtocol isAlzaHost:@"www.alza.sk"], @"alza hosts");
    CHECK(![AZURLProtocol isAlzaHost:@"image.alza.cz"] && ![AZURLProtocol isAlzaHost:@"fxalza.cz"] && ![AZURLProtocol isAlzaHost:@"notalza.cz"], @"non-api hosts");

    [gSignals removeAllObjects];
    CHECK([AZURLProtocol canInitWithRequest:[NSURLRequest requestWithURL:detail]], @"detail endpoint is intercepted");
    NSMutableURLRequest *post = [NSMutableURLRequest requestWithURL:detail];
    post.HTTPMethod = @"POST";
    CHECK(![AZURLProtocol canInitWithRequest:post], @"only GET is intercepted");
    CHECK(![AZURLProtocol canInitWithRequest:AZInternalRequest(detail)], @"tweak requests are never intercepted");
    CHECK(![AZURLProtocol canInitWithRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://webapi.alza.cz/api/catalog/v2/product/7927612/reviews"]]],
          @"weak endpoints are observed, not intercepted");
    CHECK([AZURLProtocol canInitWithRequest:[NSURLRequest requestWithURL:legacy]], @"legacy v14 product detail is intercepted");
    CHECK([AZURLProtocol canInitWithRequest:[NSURLRequest requestWithURL:commodity]], @"commodity v1 detail is intercepted");
    NSArray *expected = @[@"12541617:strong", @"12541617:strong", @"7927612:weak", @"13399273:strong", @"13399273:strong"];
    CHECK([gSignals isEqualToArray:expected], @"signals %@", gSignals);
}

static void TestHomeCreditStripping(void) {
    NSData *json = Fixture(@"alza_12541617_gold.json");
    NSData *stripped = [AZURLProtocol dataByNullingValueAtPath:@[@"alternativePriceTag"] inJSON:json];
    NSDictionary *orig = [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL];
    NSDictionary *out = stripped ? [NSJSONSerialization JSONObjectWithData:stripped options:0 error:NULL] : nil;
    CHECK(out != nil, @"stripped JSON parses");
    CHECK(out[@"alternativePriceTag"] == (id)NSNull.null, @"HomeCredit block removed");
    CHECK([out[@"mainPriceTag"] isEqual:orig[@"mainPriceTag"]] && [out[@"promoPrices"] isEqual:orig[@"promoPrices"]], @"rest untouched");

    NSString *tricky = @"{\"a\":{\"alternativePriceTag\":{\"x\":1}},\"alternativePriceTag\":{\"s\":\"}\\\"{[\",\"n\":[1,{\"k\":2}]},\"b\":\"alternativePriceTag\"}";
    NSData *res = [AZURLProtocol dataByNullingValueAtPath:@[@"alternativePriceTag"] inJSON:[tricky dataUsingEncoding:NSUTF8StringEncoding]];
    CHECK_STR([[NSString alloc] initWithData:res encoding:NSUTF8StringEncoding],
              @"{\"a\":{\"alternativePriceTag\":{\"x\":1}},\"alternativePriceTag\":null,\"b\":\"alternativePriceTag\"}");
    CHECK([AZURLProtocol dataByNullingValueAtPath:@[@"alternativePriceTag"] inJSON:[@"{\"alternativePriceTag\" : null}" dataUsingEncoding:NSUTF8StringEncoding]] == nil, @"null stays");
    CHECK([AZURLProtocol dataByNullingValueAtPath:@[@"alternativePriceTag"] inJSON:[@"{\"x\":1}" dataUsingEncoding:NSUTF8StringEncoding]] == nil, @"absent key");
    NSString *nested = @"{\"x\":[1,{\"alternativePriceTag\":{}}],\"data\":{\"n\":-1.5e3,\"priceInfoV3\":{\"alternativePriceTag\":{\"s\":\"a,}b\"},\"t\":true}}}";
    res = [AZURLProtocol dataByNullingValueAtPath:@[@"data", @"priceInfoV3", @"alternativePriceTag"] inJSON:[nested dataUsingEncoding:NSUTF8StringEncoding]];
    CHECK_STR([[NSString alloc] initWithData:res encoding:NSUTF8StringEncoding],
              @"{\"x\":[1,{\"alternativePriceTag\":{}}],\"data\":{\"n\":-1.5e3,\"priceInfoV3\":{\"alternativePriceTag\":null,\"t\":true}}}");

    NSURL *url = [NSURL URLWithString:@"https://webapi.alza.cz/api/commodity/v1/12541617/detailPriceInfoV3?country=CZ"];
    [AZCore setChartMode:AZChartModeLarge];
    CHECK([AZURLProtocol processPriceInfo:json url:url] == json, @"large mode keeps HomeCredit");
    AZProductInfo *info = [AZCore productInfoForId:@"12541617"];
    CHECK(info.hasDiscountBox && [info.headerText isEqualToString:@"Zlevněno -8\u00A0%"] && [info.primaryPriceText isEqualToString:@"20\u00A0990,-"],
          @"price box captured from the app's response");
    [AZCore setChartMode:AZChartModeCompact];
    NSDictionary *compact = [NSJSONSerialization JSONObjectWithData:[AZURLProtocol processPriceInfo:json url:url] options:0 error:NULL];
    CHECK(compact[@"alternativePriceTag"] == (id)NSNull.null, @"compact mode strips HomeCredit");
    [AZCore setChartMode:AZChartModeLarge];

    // Alza 2026.24 product page: HomeCredit is priceInfoV3.alternativePriceTag of the legacy v14 product and
    // commodity v1 responses
    for (NSArray *pair in @[@[@"alza_legacy_13399273_sk.json", @"https://www.alza.sk/api/legacy/catalog/v14/product/13399273?country=SK"],
                            @[@"alza_commodity_13399273_sk.json", @"https://webapi.alza.cz/api/commodity/v1/13399273?country=SK"]]) {
        NSData *productJson = Fixture(pair[0]);
        NSURL *productUrl = [NSURL URLWithString:pair[1]];
        CHECK([AZURLProtocol processPriceInfo:productJson url:productUrl] == productJson, @"large mode keeps %@", pair[0]);
        CHECK([[AZCore productInfoForId:@"13399273"].primaryPriceText isEqualToString:@"574\u00A0€"], @"price box captured from %@", pair[0]);
        [AZCore setChartMode:AZChartModeCompact];
        NSData *productOut = [AZURLProtocol processPriceInfo:productJson url:productUrl];
        NSDictionary *productOrig = [NSJSONSerialization JSONObjectWithData:productJson options:0 error:NULL];
        NSDictionary *productCompact = [NSJSONSerialization JSONObjectWithData:productOut options:0 error:NULL];
        CHECK([productOrig[@"priceInfoV3"][@"alternativePriceTag"] isKindOfClass:NSDictionary.class] &&
              productCompact[@"priceInfoV3"][@"alternativePriceTag"] == (id)NSNull.null, @"compact mode strips HomeCredit from %@", pair[0]);
        CHECK([productCompact[@"priceInfoV3"][@"mainPriceTag"] isEqual:productOrig[@"priceInfoV3"][@"mainPriceTag"]] &&
              [productCompact[@"name"] isEqual:productOrig[@"name"]], @"rest of %@ untouched", pair[0]);
        [AZCore setChartMode:AZChartModeLarge];
    }

    NSURL *url2 = [NSURL URLWithString:@"https://webapi.alza.cz/api/commodity/v1/7927612/detailPriceInfoV3?country=CZ"];
    [AZURLProtocol processPriceInfo:Fixture(@"alza_7927612_basic.json") url:url2];
    CHECK(![AZCore productInfoForId:@"7927612"].hasDiscountBox, @"\"Super cena\" is not a discount claim");
    CHECK([AZCore priceTagIndicatesDiscountWithHeader:@"BLACK FRIDAY" comparePrice:nil], @"campaign header");
    CHECK([AZCore priceTagIndicatesDiscountWithHeader:nil comparePrice:@"1 000,-"], @"strikethrough price");

    // Forwarded bodies are already decompressed: the app must not see gzip headers or a stale length
    NSHTTPURLResponse *gz = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/1.1"
                                                     headerFields:@{@"Content-Encoding": @"gzip", @"content-length": @"10", @"X-Id": @"1"}];
    NSDictionary *h = [AZURLProtocol response:gz forDecodedLength:1185].allHeaderFields;
    NSUInteger encodingHeaders = 0, lengthHeaders = 0;
    for (NSString *k in h) {
        if ([k caseInsensitiveCompare:@"Content-Encoding"] == NSOrderedSame) encodingHeaders++;
        if ([k caseInsensitiveCompare:@"Content-Length"] == NSOrderedSame) lengthHeaders++;
    }
    CHECK(encodingHeaders == 0 && lengthHeaders == 1 && [h[@"Content-Length"] isEqual:@"1185"] && [h[@"X-Id"] isEqual:@"1"],
          @"forwarded headers %@", h);
}

// Hits the real APIs through the tweak's clients (not part of the default run).
static void LiveSmoke(void) {
    __block BOOL historyDone = NO, tiersDone = NO;
    [AZHlidacShopuClient.shared fetchPriceHistoryForCommodityId:@"12541617" productName:nil callback:^(AZPriceHistoryData *d, NSError *e) {
        printf("live Hlídač: points=%lu real=%.1f%% name=%s error=%s\n", (unsigned long)d.currentPricePoints.count,
               [d calculateHlidacShopuDiscount].realDiscountPercent.doubleValue, d.productName.UTF8String, e.description.UTF8String);
        historyDone = YES;
    }];
    [AZBenefitPricesClient.shared fetchBenefitPricesForCommodityId:@"12541617" country:@"CZ" callback:^(AZBenefitPriceData *d, NSError *e) {
        printf("live tiers: %lu tiers lowest=%s error=%s\n", (unsigned long)d.allTiers.count,
               d ? [d formatPrice:d.lowestPrice].UTF8String : "-", e.description.UTF8String);
        tiersDone = YES;
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:30];
    while (!(historyDone && tiersDone) && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    CHECK(historyDone && tiersDone, @"live callbacks delivered");
}

// Compact chart placement: the price row is found from the rendered page strip below the product title.
static void FillRect(uint8_t *px, NSInteger bpr, NSInteger x, NSInteger y, NSInteger w, NSInteger h, uint32_t rgb) {
    for (NSInteger j = y; j < y + h; j++) {
        for (NSInteger i = x; i < x + w; i++) {
            uint8_t *p = px + j * bpr + i * 4;
            p[0] = (rgb >> 16) & 0xFF; p[1] = (rgb >> 8) & 0xFF; p[2] = rgb & 0xFF; p[3] = 0xFF;
        }
    }
}

static void TestPriceRowScan(void) {
    const NSInteger w = 300, h = 220, bpr = w * 4;
    NSMutableData *buffer = [NSMutableData dataWithLength:(NSUInteger)(bpr * h)];
    uint8_t *px = buffer.mutableBytes;
    FillRect(px, bpr, 0, 0, w, h, 0xF2F2F7);       // page background
    FillRect(px, bpr, 10, 8, 120, 12, 0xF5C518);   // rating stars (yellow, not price red)
    FillRect(px, bpr, 10, 40, 70, 22, 0xCA0505);   // price "574 €"
    FillRect(px, bpr, 10, 66, 90, 10, 0x111827);   // "without VAT" line
    FillRect(px, bpr, 10, 150, 280, 30, 0xFFF7D6); // next full-width box ("Buy with code …")
    FillRect(px, bpr, 40, 160, 60, 10, 0xCA0505);  // red price inside that box: must not extend the first run

    AZPixelRect price, room;
    CHECK(AZFindPriceRow(px, w, h, bpr, 140, 50, &price, &room), @"price row found");
    CHECK(price.x == 10 && price.y == 40 && price.width == 70 && price.height == 22,
          @"price rect %ld,%ld %ldx%ld", (long)price.x, (long)price.y, (long)price.width, (long)price.height);
    CHECK(room.x == 135 && room.width == 153 && room.y == 36 && room.height == 114,
          @"free room right of the price up to the next box: %ld,%ld %ldx%ld", (long)room.x, (long)room.y, (long)room.width, (long)room.height);

    FillRect(px, bpr, 200, 80, 60, 20, 0x333333);  // something sits right of the price (e.g. HomeCredit still there)
    CHECK(!AZFindPriceRow(px, w, h, bpr, 140, 50, &price, &room), @"no placement without free room");

    FillRect(px, bpr, 0, 0, w, h, 0xF2F2F7);
    FillRect(px, bpr, 240, 40, 40, 20, 0xCA0505);  // only a red badge on the right edge
    CHECK(!AZFindPriceRow(px, w, h, bpr, 140, 50, &price, &room), @"red on the right is not the price");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        gSignals = [NSMutableArray array];
        gFixtures = [[[NSString stringWithUTF8String:argv[0]] stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Fixtures"];
        if (argc > 2) gFixtures = [NSString stringWithUTF8String:argv[2]];

        TestSharedLinks();
        TestMarketDetection();
        TestDiscountMethodology();
        TestHlidacParsing();
        TestRealPriceChange();
        TestRemoteConfigFilter();
        TestReferralSettings();
        TestReferralPreview();
        TestTierParsing();
        TestTierMath();
        TestTrafficDetection();
        TestHomeCreditStripping();
        TestPriceRowScan();
        if (argc > 1 && strcmp(argv[1], "--live") == 0) LiveSmoke();

        printf("%d checks, %d failures\n", gChecks, gFailures);
        return gFailures ? 1 : 0;
    }
}
