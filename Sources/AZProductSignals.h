// Foundation-only bridge from the network layer to the UI-side product tracker.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Called (any thread) when the app requests data for a product.
/// strong = product-detail price endpoint (detailPriceInfo); weak = any other product-scoped endpoint.
/// Implemented by AZProductTracker.
void AZNoteProductRequest(NSString *commodityId, BOOL strong);

NS_ASSUME_NONNULL_END
