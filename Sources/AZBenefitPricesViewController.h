// Port of BenefitPricesDialog.java: tier price table with promo filters and copy actions.

#import "AZUI.h"
#import "AZBenefitPriceData.h"

NS_ASSUME_NONNULL_BEGIN

@interface AZBenefitPricesViewController : AZDialogViewController
- (instancetype)initWithCommodityId:(NSString *)commodityId initialData:(nullable AZBenefitPriceData *)data;
@end

NS_ASSUME_NONNULL_END
