// Port of PriceHistoryData.java (Hlídač shopů price history + real discount methodology).

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface AZPricePoint : NSObject
@property (nonatomic, readonly) NSTimeInterval timestamp; // seconds since 1970
@property (nonatomic, readonly) double price;             // NaN marks a gap (original price only)
+ (instancetype)pointWithTimestamp:(NSTimeInterval)timestamp price:(double)price;
@end

@interface AZDiscountCalculation : NSObject
@property (nonatomic, readonly, nullable) NSNumber *realDiscountPercent;
@property (nonatomic, readonly, nullable) NSNumber *referencePrice;
@property (nonatomic, readonly, copy) NSString *methodologyNote;
@end

@interface AZPriceHistoryData : NSObject
@property (nonatomic, readonly, copy, nullable) NSString *commodityId;
@property (nonatomic, readonly, copy, nullable) NSString *productName;
@property (nonatomic, readonly, nullable) NSNumber *currentPrice;
@property (nonatomic, readonly, nullable) NSNumber *commonPrice;
@property (nonatomic, readonly, nullable) NSNumber *minPrice;
@property (nonatomic, readonly, nullable) NSNumber *maxPrice;
@property (nonatomic, readonly, nullable) NSNumber *realDiscount;
@property (nonatomic, readonly, nullable) NSNumber *claimedDiscount;
@property (nonatomic, readonly, copy) NSArray<AZPricePoint *> *currentPricePoints;
@property (nonatomic, readonly, copy) NSArray<AZPricePoint *> *originalPricePoints;

- (instancetype)initWithCommodityId:(nullable NSString *)commodityId
                        productName:(nullable NSString *)productName
                       currentPrice:(nullable NSNumber *)currentPrice
                        commonPrice:(nullable NSNumber *)commonPrice
                           minPrice:(nullable NSNumber *)minPrice
                           maxPrice:(nullable NSNumber *)maxPrice
                       realDiscount:(nullable NSNumber *)realDiscount
                    claimedDiscount:(nullable NSNumber *)claimedDiscount
                 currentPricePoints:(nullable NSArray<AZPricePoint *> *)current
                originalPricePoints:(nullable NSArray<AZPricePoint *> *)original NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

+ (instancetype)emptyWithCommodityId:(nullable NSString *)commodityId productName:(nullable NSString *)productName;

- (BOOL)hasData;
/// Real discount according to Hlídač shopů methodology. `now` is injectable for tests.
- (AZDiscountCalculation *)calculateHlidacShopuDiscount;
- (AZDiscountCalculation *)calculateHlidacShopuDiscountAt:(NSTimeInterval)now;
/// Signed real price change in percent as Hlídač shopů reports it: positive = real discount,
/// negative = price increase ("podle nás zdraženo"), 0 = none. Prefers the API value, falls back to
/// the own calculation.
- (double)realPriceChangePercent;
@end

NS_ASSUME_NONNULL_END
