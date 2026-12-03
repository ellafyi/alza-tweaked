// Port of BenefitPricesButtonView.java: compact card that opens the benefit prices dialog.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AZBenefitPricesButtonView : UIView
@property (nonatomic, copy, readonly, nullable) NSString *commodityId;
- (void)loadCommodityId:(NSString *)commodityId;
@end

NS_ASSUME_NONNULL_END
