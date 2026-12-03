// Port of PriceHistoryChartView.java: Hlídač shopů price history card (large / collapsed / compact).

#import <UIKit/UIKit.h>
#import "AZPriceHistoryData.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, AZChartState) {
    AZChartStateLoading,
    AZChartStateLoaded,
    AZChartStateEmpty,
    AZChartStateError,
    AZChartStateUnsupportedCountry,
};

@interface AZPriceHistoryChartView : UIView
@property (nonatomic, copy, readonly, nullable) NSString *commodityId;
@property (nonatomic, strong, readonly, nullable) AZPriceHistoryData *data;
@property (nonatomic, readonly) AZChartState state;
@property (nonatomic, readonly) BOOL collapsed;
/// Called when the preferred height changes (collapse/expand).
@property (nonatomic, copy, nullable) void (^heightDidChange)(void);

/// Binds the view to a product and loads its history (no-op if already bound and loaded).
- (void)loadCommodityId:(NSString *)commodityId;
- (CGFloat)preferredHeight;
@end

NS_ASSUME_NONNULL_END
