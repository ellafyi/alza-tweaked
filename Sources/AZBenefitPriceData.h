// Port of BenefitPriceData.java: tier prices (Gold, Silver, ISIC, Bronze, B2B, Basic) + discount calculator.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, AZTierType) {
    AZTierGold = 0,
    AZTierSilver,
    AZTierIsic,
    AZTierBronze,
    AZTierB2B,
    AZTierBasic,
};
#define AZTierCount 6

NSString *AZTierDisplayName(AZTierType tier);
NSString *AZTierPgrik(AZTierType tier);
NSInteger AZTierOrder(AZTierType tier);
BOOL AZTierIsReference(AZTierType tier);
uint32_t AZTierBgColor(AZTierType tier, BOOL dark);   // 0xAARRGGBB
uint32_t AZTierTextColor(AZTierType tier, BOOL dark); // 0xAARRGGBB

typedef NS_ENUM(NSInteger, AZPromoType) {
    AZPromoNone,
    AZPromoAlzaPlus, // priceType == 4
    AZPromoCashback, // priceType == 1
    AZPromoTradeIn,  // priceType == 2 (Výkupní bonus)
    AZPromoCoupon,   // discountCouponCode present
};

@interface AZPromoItem : NSObject
@property (nonatomic, readonly) NSInteger priceType;
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy, nullable) NSString *discountCouponCode;
@property (nonatomic, readonly, copy, nullable) NSString *primaryPrice;
@property (nonatomic, readonly) double amount;
@property (nonatomic, readonly) AZPromoType promoType;
- (instancetype)initWithPriceType:(NSInteger)priceType name:(nullable NSString *)name coupon:(nullable NSString *)coupon
                     primaryPrice:(nullable NSString *)primaryPrice amount:(double)amount;
@end

@interface AZTierResult : NSObject
@property (nonatomic, readonly) AZTierType tier;
@property (nonatomic, readonly, copy, nullable) NSString *rawPrimaryPrice;
@property (nonatomic, readonly) double mainAmount;
@property (nonatomic, readonly, nullable) NSNumber *comparePrice;
@property (nonatomic, readonly, copy, nullable) NSString *comparePriceString;
@property (nonatomic, readonly) NSInteger priceType;
@property (nonatomic, readonly) NSInteger priceGroupType;
@property (nonatomic, readonly) BOOL hidden;
@property (nonatomic, readonly, copy) NSString *source; // "api" / "inferred"
@property (nonatomic, readonly, copy) NSArray<AZPromoItem *> *promoPrices;
@property (nonatomic, readonly, copy, nullable) NSString *headerText;

// Computed according to the user's promo filters
@property (nonatomic) double finalAmount;
@property (nonatomic, copy, nullable) NSString *finalPriceFormatted;
@property (nonatomic, strong, nullable) AZPromoItem *selectedPromo;
@property (nonatomic, strong, nullable) NSNumber *discountPercent;
@property (nonatomic, strong, nullable) NSNumber *discountBase;

- (instancetype)initWithTier:(AZTierType)tier rawPrimaryPrice:(nullable NSString *)raw mainAmount:(double)mainAmount
                comparePrice:(nullable NSNumber *)comparePrice comparePriceString:(nullable NSString *)compareStr
                   priceType:(NSInteger)priceType priceGroupType:(NSInteger)priceGroupType hidden:(BOOL)hidden
                      source:(nullable NSString *)source promoPrices:(nullable NSArray<AZPromoItem *> *)promos
                  headerText:(nullable NSString *)headerText;
- (AZTierResult *)copyForTier:(AZTierType)tier source:(NSString *)source;
@end

@interface AZTierGroup : NSObject
@property (nonatomic, readonly) NSMutableArray<AZTierResult *> *items;
@property (nonatomic) BOOL isOtherSummary;
- (double)finalAmount;
- (nullable NSNumber *)discountPercent;
- (nullable AZPromoItem *)selectedPromo;
- (nullable NSString *)finalPriceFormatted;
- (nullable NSNumber *)comparePrice;
- (BOOL)hasBasic;
@end

@interface AZBenefitPriceData : NSObject
@property (nonatomic, readonly, copy) NSString *commodityId;
@property (nonatomic, readonly, copy) NSString *country;
@property (nonatomic, readonly, copy) NSString *currency;
@property (nonatomic, readonly) double lowestPrice;
@property (nonatomic, readonly) AZTierType lowestPriceTier;
@property (nonatomic, readonly) BOOL hasLowestPriceTier;
@property (nonatomic, readonly, nullable) NSNumber *maxDiscountPercent;
@property (nonatomic, readonly) BOOL hasAnyPromo;
@property (nonatomic, readonly) BOOL hasAlzaPlusPromo;
@property (nonatomic, readonly) BOOL hasCashbackPromo;
@property (nonatomic, readonly) BOOL hasTradeInPromo;

- (instancetype)initWithCommodityId:(NSString *)commodityId country:(nullable NSString *)country currency:(nullable NSString *)currency;
- (void)addTierResult:(AZTierResult *)result;
/// Text produced by "Kopírovat nabídku".
- (NSString *)offerTextWithProductName:(nullable NSString *)productName sk:(BOOL)sk;
- (nullable AZTierResult *)tier:(AZTierType)tier;
/// Present tiers in enum order (Gold … Basic).
- (NSArray<AZTierResult *> *)allTiers;
- (void)recomputeWithAlzaPlus:(BOOL)enableAlzaPlus cashback:(BOOL)enableCashback tradeIn:(BOOL)enableTradeIn;
- (NSString *)formatPrice:(double)price;
- (BOOL)areAllPricesEqual;
- (BOOL)isAnyTierCheaperThanBasic;
- (NSArray<AZTierGroup *> *)groupedDisplayRows;
+ (BOOL)isSamePromo:(nullable AZPromoItem *)p1 as:(nullable AZPromoItem *)p2;
@end

NS_ASSUME_NONNULL_END
