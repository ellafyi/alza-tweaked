// Network clients: Hlídač shopů price history + Alza benefit tier prices.
// Ports of HlidacShopuClient.java and AlzaBenefitPricesClient.java.

#import <Foundation/Foundation.h>
#import "AZPriceHistoryData.h"
#import "AZBenefitPriceData.h"

NS_ASSUME_NONNULL_BEGIN

/// NSURLProtocol property marking requests issued by the tweak itself.
extern NSString *const AZInternalRequestKey;

/// Ephemeral session used for all tweak requests.
NSURLSession *AZInternalSession(void);
/// Marks a request as tweak-internal so AZURLProtocol does not intercept it.
NSMutableURLRequest *AZInternalRequest(NSURL *url);

typedef void (^AZPriceHistoryCallback)(AZPriceHistoryData *_Nullable data, NSError *_Nullable error);
typedef void (^AZBenefitPricesCallback)(AZBenefitPriceData *_Nullable data, NSError *_Nullable error);

@interface AZHlidacShopuClient : NSObject
+ (instancetype)shared;
/// Callback is invoked on the main queue.
- (void)fetchPriceHistoryForCommodityId:(NSString *)commodityId
                            productName:(nullable NSString *)productName
                               callback:(AZPriceHistoryCallback)callback;
/// Parses a /v2/detail response body. Exposed for tests.
+ (AZPriceHistoryData *)parseResponse:(NSData *)body commodityId:(nullable NSString *)commodityId productName:(nullable NSString *)productName;
@end

@interface AZBenefitPricesClient : NSObject
+ (instancetype)shared;
/// Callback is invoked on the main queue.
- (void)fetchBenefitPricesForCommodityId:(NSString *)commodityId
                                 country:(NSString *)country
                                callback:(AZBenefitPricesCallback)callback;
/// Parses a detailPriceInfoV3 response body for one tier. Exposed for tests.
+ (nullable AZTierResult *)parseTier:(AZTierType)tier body:(NSData *)body commodityId:(nullable NSString *)commodityId;
+ (double)parseNumericAmount:(nullable NSString *)string;
@end

NS_ASSUME_NONNULL_END
