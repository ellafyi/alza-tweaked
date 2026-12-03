// Observes the app's Alza API traffic (product detection + market detection) and, for the product
// price endpoint, reads the price box and removes the HomeCredit/installments block in compact mode
// (replaces the Android ProductPrices.getAlternativePrice() hook).

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface AZURLProtocol : NSURLProtocol
/// Returns a copy of `json` with the top-level `key` set to null, or nil when the key is absent/already null.
+ (nullable NSData *)dataByNullingTopLevelKey:(NSString *)key inJSON:(NSData *)json;
/// Product ID from a product-detail price endpoint URL, or nil.
+ (nullable NSString *)detailCommodityIdFromURL:(NSURL *)url;
/// Product ID from any other product-scoped Alza URL, or nil.
+ (nullable NSString *)weakCommodityIdFromURL:(NSURL *)url;
+ (BOOL)isAlzaHost:(nullable NSString *)host;
@end

/// Adds AZURLProtocol to a session configuration (no-op for background sessions or if present).
void AZInstallProtocolInConfiguration(NSURLSessionConfiguration *_Nullable configuration);

NS_ASSUME_NONNULL_END
