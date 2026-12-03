#import "AZBenefitPricesButtonView.h"
#import "AZBenefitPricesViewController.h"
#import "AZCore.h"
#import "AZDraw.h"
#import "AZNetwork.h"

@implementation AZBenefitPricesButtonView {
    AZBenefitPriceData *_data;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap)]];
        // Refresh the price snippet after promo toggles change in the dialog
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(setNeedsDisplay)
                                                   name:AZSettingsDidChangeNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (CGSize)intrinsicContentSize {
    return CGSizeMake(UIViewNoIntrinsicMetric, 36.0);
}

- (void)loadCommodityId:(NSString *)commodityId {
    if (commodityId.length == 0 || [commodityId isEqualToString:@"0"]) return;
    BOOL changed = ![commodityId isEqualToString:_commodityId];
    _commodityId = [commodityId copy];
    if (!changed && _data) return;
    _data = nil;
    [self setNeedsDisplay];

    NSString *targetId = commodityId;
    __weak typeof(self) weakSelf = self;
    [AZBenefitPricesClient.shared fetchBenefitPricesForCommodityId:commodityId
                                                           country:(AZCore.isSlovak ? @"SK" : @"CZ")
                                                          callback:^(AZBenefitPriceData *data, NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_ || ![targetId isEqualToString:self_.commodityId]) return;
        if (error) {
            AZLog(@"fetchData onError for %@: %@", targetId, error);
            return;
        }
        self_->_data = data;
        [self_ setNeedsDisplay];
    }];
}

- (void)handleTap {
    if (_commodityId.length == 0) return;
    [[[AZBenefitPricesViewController alloc] initWithCommodityId:_commodityId initialData:_data] presentFromTopViewController];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    BOOL dark = AZIsDark(self.traitCollection);
    BOOL sk = AZCore.isSlovak;
    CGFloat height = self.bounds.size.height;

    CGRect card = CGRectInset(self.bounds, 1.0, 1.0);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:card cornerRadius:8.0];
    [AZColor(dark ? 0x1E1E1E : 0xF7F7F8) setFill];
    [path fill];
    path.lineWidth = 1.0;
    [AZColor(dark ? 0x333333 : 0xE5E5EA) setStroke];
    [path stroke];

    CGFloat centerY = height / 2.0;

    // 1. Left colored dots (Gold, ISIC, B2B)
    CGFloat r = 3.2;
    CGFloat dotX = CGRectGetMinX(card) + 10.0;
    for (NSNumber *rgb in @[@0xFFD500, @0x3CBA9C, @0x3A349F]) {
        [AZColor(rgb.unsignedIntValue) setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(dotX - r, centerY - r, 2 * r, 2 * r)] fill];
        if (rgb.unsignedIntValue != 0x3A349F) dotX += r * 2 + 3.5;
    }

    // 2. Title
    UIFont *titleFont = AZFont(12.0, YES);
    CGFloat textX = dotX + r + 8.0;
    NSString *title = sk ? @"Cenníky Alzy (Gold, ISIC, B2B…)" : @"Ceníky Alzy (Gold, ISIC, B2B…)";
    AZDrawText(title, textX, AZCenteredBaseline(centerY, titleFont), titleFont, AZColor(dark ? 0xF3F4F6 : 0x111827));

    // 3. Right side: lowest price snippet + chevron
    UIFont *chevronFont = AZFont(13.5, YES);
    CGFloat rightX = CGRectGetMaxX(card) - 10.0;
    NSString *chevron = @"›";
    CGFloat chevronW = AZTextWidth(chevron, chevronFont);
    AZDrawText(chevron, rightX - chevronW, AZCenteredBaseline(centerY, chevronFont), chevronFont, AZColor(0x8E8E93));

    CGFloat snippetRight = rightX - chevronW - 6.0;
    if (_data && _data.lowestPrice > 0) {
        NSString *snippet;
        UIColor *color;
        if (!_data.isAnyTierCheaperThanBasic) {
            snippet = sk ? @"Rovnaká cena" : @"Stejná cena";
            color = AZColor(0x8E8E93);
        } else {
            NSString *tierName = _data.hasLowestPriceTier ? AZTierDisplayName(_data.lowestPriceTier) : @"od";
            snippet = [NSString stringWithFormat:@"%@: %@", tierName, [_data formatPrice:_data.lowestPrice]];
            color = AZColor(0x00A651);
        }
        UIFont *priceFont = AZFont(11.5, YES);
        CGFloat w = AZTextWidth(snippet, priceFont);
        if (snippetRight - w > textX + AZTextWidth(title, titleFont) + 8.0) {
            AZDrawText(snippet, snippetRight - w, AZCenteredBaseline(centerY, priceFont), priceFont, color);
        }
    }
}

@end
