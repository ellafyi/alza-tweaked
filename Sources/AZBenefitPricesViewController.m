#import "AZBenefitPricesViewController.h"
#import "AZSettingsViewController.h"
#import "AZCore.h"
#import "AZDraw.h"
#import "AZNetwork.h"

static const uint32_t kGreen = 0x00A651;

@implementation AZBenefitPricesViewController {
    NSString *_commodityId;
    AZBenefitPriceData *_data;
    AZLabel *_subtitle;
    UIView *_loadingView;
    AZLabel *_loadingText;
    UIStackView *_content;
    UIColor *_textNormal, *_textMuted, *_priceColor, *_borderColor;
}

- (instancetype)initWithCommodityId:(NSString *)commodityId initialData:(AZBenefitPriceData *)data {
    if ((self = [super init])) {
        _commodityId = [commodityId copy];
        _data = data;
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (NSString *)productName {
    return [AZCore productInfoForId:_commodityId].name;
}

- (void)buildContent {
    BOOL dark = self.dark, sk = self.sk;
    _textNormal = AZColor(dark ? 0xF3F4F6 : 0x111827);
    _textMuted = AZColor(dark ? 0x8E8E93 : 0x6B7280);
    _priceColor = AZColor(dark ? 0xEF4444 : 0xCA0505);
    _borderColor = AZColor(dark ? 0x333333 : 0xE5E5EA);
    UIStackView *stack = self.contentStack;

    // 1. Header (Title + Subtitle + Settings + Close)
    UIStackView *header = [UIStackView new];
    header.axis = UILayoutConstraintAxisHorizontal;
    header.alignment = UIStackViewAlignmentCenter;
    header.spacing = 4;

    UIStackView *titleCol = [UIStackView new];
    titleCol.axis = UILayoutConstraintAxisVertical;
    [titleCol addArrangedSubview:[AZLabel labelWithText:(sk ? @"Ceny cenníkov" : @"Ceny ceníků") size:17 bold:YES color:_textNormal]];
    _subtitle = [AZLabel labelWithText:nil size:11.5 bold:NO color:_textMuted];
    _subtitle.numberOfLines = 1;
    _subtitle.lineBreakMode = NSLineBreakByTruncatingTail;
    [titleCol addArrangedSubview:_subtitle];
    [self updateSubtitle];
    [titleCol setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [titleCol setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [header addArrangedSubview:titleCol];

    [header addArrangedSubview:[self headerButton:@"⚙︎" action:@selector(openSettings)]];
    [header addArrangedSubview:[self headerButton:@"✕" action:@selector(close)]];
    [stack addArrangedSubview:header];
    [stack addArrangedSubview:[self dividerWithVerticalMargin:10]];

    // Loading container
    UIStackView *loading = [UIStackView new];
    loading.axis = UILayoutConstraintAxisVertical;
    loading.alignment = UIStackViewAlignmentCenter;
    loading.spacing = 8;
    loading.layoutMarginsRelativeArrangement = YES;
    loading.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(24, 0, 24, 0);
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    [spinner startAnimating];
    [loading addArrangedSubview:spinner];
    _loadingText = [AZLabel labelWithText:(sk ? @"Načítavam cenníky..." : @"Načítám ceníky...") size:13 bold:NO color:_textMuted];
    [loading addArrangedSubview:_loadingText];
    _loadingView = loading;
    [stack addArrangedSubview:loading];

    _content = [UIStackView new];
    _content.axis = UILayoutConstraintAxisVertical;
    _content.hidden = YES;
    [stack addArrangedSubview:_content];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(productInfoChanged:)
                                               name:AZProductInfoDidChangeNotification object:nil];

    if (_data) {
        [self render];
    } else {
        __weak typeof(self) weakSelf = self;
        [AZBenefitPricesClient.shared fetchBenefitPricesForCommodityId:_commodityId country:(sk ? @"SK" : @"CZ")
                                                              callback:^(AZBenefitPriceData *data, NSError *error) {
            typeof(self) self_ = weakSelf;
            if (!self_) return;
            if (!data) {
                self_->_loadingText.text = sk ? @"Chyba načítania cenníkov" : @"Chyba načtení ceníků";
                return;
            }
            self_->_data = data;
            [self_ render];
        }];
    }
}

- (UIButton *)headerButton:(NSString *)title action:(SEL)action {
    UIButton *b = AZButton(title, AZFont(17, YES), _textMuted, nil, 0, NSDirectionalEdgeInsetsMake(4, 8, 4, 4), nil);
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return b;
}

- (void)updateSubtitle {
    NSString *name = [self productName];
    if (name.length) _subtitle.text = name;
    else _subtitle.text = [@"ID: " stringByAppendingString:_commodityId];
}

- (void)productInfoChanged:(NSNotification *)n {
    if ([n.userInfo[@"commodityId"] isEqualToString:_commodityId]) [self updateSubtitle];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)openSettings {
    UIViewController *presenter = self.presentingViewController;
    [self dismissViewControllerAnimated:YES completion:^{
        AZSettingsViewController *settings = [AZSettingsViewController new];
        [presenter presentViewController:settings animated:YES completion:nil];
    }];
}

// MARK: Rendering

- (AZLabel *)badge:(NSString *)text size:(CGFloat)size fg:(UIColor *)fg bg:(UIColor *)bg radius:(CGFloat)radius {
    AZLabel *l = [AZLabel labelWithText:text size:size bold:YES color:fg];
    l.numberOfLines = 1;
    l.textAlignment = NSTextAlignmentCenter;
    l.backgroundColor = bg;
    l.layer.cornerRadius = radius;
    l.clipsToBounds = YES;
    return l;
}

- (AZLabel *)discountPill:(double)percent size:(CGFloat)size {
    AZLabel *pill = [self badge:[NSString stringWithFormat:@"−%lld %%", AZRound(percent)] size:size fg:UIColor.whiteColor bg:AZColor(kGreen) radius:4];
    return pill;
}

- (NSAttributedString *)strike:(NSString *)text color:(UIColor *)color size:(CGFloat)size {
    return [[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: AZFont(size, NO),
        NSForegroundColorAttributeName: color,
        NSStrikethroughStyleAttributeName: @(NSUnderlineStyleSingle),
    }];
}

- (void)render {
    if (!_data) return;
    BOOL dark = self.dark, sk = self.sk;
    _loadingView.hidden = YES;
    _content.hidden = NO;
    for (UIView *v in _content.arrangedSubviews) [v removeFromSuperview];

    BOOL enablePlus = AZCore.isAlzaPlusPromosEnabled;
    BOOL enableCashback = AZCore.isCashbackPromosEnabled;
    BOOL enableTradeIn = AZCore.isTradeInPromosEnabled;
    [_data recomputeWithAlzaPlus:enablePlus cashback:enableCashback tradeIn:enableTradeIn];

    if ([_data areAllPricesEqual]) {
        [_content addArrangedSubview:[self equalPricesBox]];
    } else {
        [self addTierTable];
    }

    // Quick filter chips (only if at least one promo is available)
    if (_data.hasAlzaPlusPromo || _data.hasCashbackPromo || _data.hasTradeInPromo) {
        [_content addArrangedSubview:[self dividerWithVerticalMargin:8]];
        UIScrollView *chipScroll = [UIScrollView new];
        chipScroll.showsHorizontalScrollIndicator = NO;
        UIStackView *chips = [UIStackView new];
        chips.axis = UILayoutConstraintAxisHorizontal;
        chips.spacing = 6;
        chips.translatesAutoresizingMaskIntoConstraints = NO;
        [chipScroll addSubview:chips];
        [NSLayoutConstraint activateConstraints:@[
            [chips.leadingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.leadingAnchor],
            [chips.trailingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.trailingAnchor],
            [chips.topAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.topAnchor],
            [chips.bottomAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.bottomAnchor constant:-8],
            [chipScroll.frameLayoutGuide.heightAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.heightAnchor],
        ]];
        if (_data.hasAlzaPlusPromo) {
            [chips addArrangedSubview:[self chip:(enablePlus ? @"✓ AlzaPlus+" : @"+ AlzaPlus+") active:enablePlus action:@selector(toggleAlzaPlus)]];
        }
        if (_data.hasCashbackPromo) {
            [chips addArrangedSubview:[self chip:(enableCashback ? @"✓ Cashback" : @"+ Cashback") active:enableCashback action:@selector(toggleCashback)]];
        }
        if (_data.hasTradeInPromo) {
            [chips addArrangedSubview:[self chip:(enableTradeIn ? @"✓ Výkup" : @"+ Výkup") active:enableTradeIn action:@selector(toggleTradeIn)]];
        }
        [_content addArrangedSubview:chipScroll];
    }

    // Bottom action buttons
    UIStackView *buttons = [UIStackView new];
    buttons.axis = UILayoutConstraintAxisHorizontal;
    buttons.distribution = UIStackViewDistributionFillEqually;
    buttons.spacing = 8;
    [buttons.heightAnchor constraintEqualToConstant:38].active = YES;

    UIButton *offer = [self actionButton:(sk ? @"Kopírovať ponuku" : @"Kopírovat nabídku") color:AZColor(kGreen) action:@selector(copyOffer)];
    NSString *sample = [self productUrl];
    BOOL fx = ![sample isEqualToString:[AZCore rewriteUrlToFxAlzaIfEnabled:sample]];
    UIButton *link = [self actionButton:(fx ? @"FxAlza odkaz" : (sk ? @"Kopírovať odkaz" : @"Kopírovat odkaz"))
                                  color:(fx ? AZColor(0x5865F2) : AZColor(dark ? 0x374151 : 0x4B5563))
                                 action:@selector(copyLink)];
    [buttons addArrangedSubview:offer];
    [buttons addArrangedSubview:link];
    [_content addArrangedSubview:AZSpacer(10)];
    [_content addArrangedSubview:buttons];
}

- (UIView *)equalPricesBox {
    BOOL dark = self.dark, sk = self.sk;
    UIView *box = [UIView new];
    box.backgroundColor = AZColor(dark ? 0x252525 : 0xF3F4F6);
    box.layer.cornerRadius = 10;

    UIStackView *col = [UIStackView new];
    col.axis = UILayoutConstraintAxisVertical;
    col.alignment = UIStackViewAlignmentCenter;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:col];
    [NSLayoutConstraint activateConstraints:@[
        [col.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:16],
        [col.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-16],
        [col.topAnchor constraintEqualToAnchor:box.topAnchor constant:16],
        [col.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-16],
    ]];

    // Row 1: mini badges for all tiers, sharing the box width (6 badges do not fit at natural size)
    UIStackView *mini = [UIStackView new];
    mini.axis = UILayoutConstraintAxisHorizontal;
    mini.distribution = UIStackViewDistributionFillEqually;
    mini.spacing = 4;
    for (int t = 0; t < AZTierCount; t++) {
        AZLabel *b = [self badge:AZTierDisplayName(t) size:10 fg:AZColorARGB(AZTierTextColor(t, dark)) bg:AZColorARGB(AZTierBgColor(t, dark)) radius:3];
        b.insets = UIEdgeInsetsMake(2, 3, 2, 3);
        b.adjustsFontSizeToFitWidth = YES;
        b.minimumScaleFactor = 0.6;
        [mini addArrangedSubview:b];
    }
    [col addArrangedSubview:mini];
    [mini.widthAnchor constraintEqualToAnchor:col.widthAnchor].active = YES;

    // Row 2 + 3: message and subtext
    AZLabel *msg = [AZLabel labelWithText:(sk ? @"Všetky cenníky majú rovnakú cenu" : @"Všechny ceníky mají stejnou cenu") size:14 bold:YES color:_textNormal];
    msg.textAlignment = NSTextAlignmentCenter;
    [col addArrangedSubview:AZSpacer(12)];
    [col addArrangedSubview:msg];
    AZLabel *sub = [AZLabel labelWithText:(sk ? @"Pri tomto produkte nie je dostupná žiadna dodatočná cenníková zľava."
                                             : @"U tohoto produktu není dostupná žádná dodatečná ceníková sleva.")
                                     size:12 bold:NO color:AZColor(0x8E8E93)];
    sub.textAlignment = NSTextAlignmentCenter;
    [col addArrangedSubview:AZSpacer(2)];
    [col addArrangedSubview:sub];

    // Row 4: single price + optional discount pill
    AZTierResult *sample = [_data allTiers].firstObject;
    UIStackView *priceRow = [UIStackView new];
    priceRow.axis = UILayoutConstraintAxisHorizontal;
    priceRow.alignment = UIStackViewAlignmentCenter;
    priceRow.spacing = 8;
    [priceRow addArrangedSubview:[AZLabel labelWithText:sample.finalPriceFormatted size:18 bold:YES color:_priceColor]];
    if (sample.discountPercent && sample.discountPercent.doubleValue >= 0.5) {
        AZLabel *pill = [self discountPill:sample.discountPercent.doubleValue size:11.5];
        pill.insets = UIEdgeInsetsMake(2, 6, 2, 6);
        [priceRow addArrangedSubview:pill];
    }
    [col addArrangedSubview:AZSpacer(12)];
    [col addArrangedSubview:priceRow];

    if (sample.discountBase && sample.discountBase.doubleValue > sample.finalAmount) {
        AZLabel *comp = [AZLabel new];
        comp.attributedText = [self strike:[(sk ? @"Pôvodná cena: " : @"Původní cena: ") stringByAppendingString:[_data formatPrice:sample.discountBase.doubleValue]]
                                     color:AZColor(0x8E8E93) size:11.5];
        [col addArrangedSubview:AZSpacer(4)];
        [col addArrangedSubview:comp];
    }
    return box;
}

- (void)addTierTable {
    BOOL dark = self.dark, sk = self.sk;

    // Table header row
    UIStackView *th = [UIStackView new];
    th.axis = UILayoutConstraintAxisHorizontal;
    th.alignment = UIStackViewAlignmentCenter;
    th.layoutMarginsRelativeArrangement = YES;
    th.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 0, 6, 0);
    AZLabel *thTier = [AZLabel labelWithText:(sk ? @"CENNÍK" : @"CENÍK") size:11 bold:YES color:_textMuted];
    AZLabel *thPrice = [AZLabel labelWithText:@"CENA" size:11 bold:YES color:_textMuted];
    thPrice.insets = UIEdgeInsetsMake(0, 10, 0, 0);
    AZLabel *thDisc = [AZLabel labelWithText:(sk ? @"ZĽAVA" : @"SLEVA") size:11 bold:YES color:_textMuted];
    thDisc.textAlignment = NSTextAlignmentRight;
    [th addArrangedSubview:AZFixedSize(thTier, 114, 0)];
    [th addArrangedSubview:thPrice];
    [th addArrangedSubview:AZFixedSize(thDisc, 68, 0)];
    [_content addArrangedSubview:th];

    NSNumber *highestCompare = nil;
    for (AZTierGroup *group in [_data groupedDisplayRows]) {
        NSNumber *comp = group.comparePrice;
        if (comp && (!highestCompare || comp.doubleValue > highestCompare.doubleValue)) highestCompare = comp;

        UIStackView *row = [UIStackView new];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentCenter;
        row.layoutMarginsRelativeArrangement = YES;
        row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(6, 0, 6, 0);

        // 1. Badges column (114pt)
        UIView *badgeCol = AZFixedSize([UIView new], 114, 0);
        UIStackView *badges = [UIStackView new];
        badges.axis = UILayoutConstraintAxisHorizontal;
        badges.alignment = UIStackViewAlignmentCenter;
        badges.spacing = 4;
        badges.translatesAutoresizingMaskIntoConstraints = NO;
        [badgeCol addSubview:badges];
        [NSLayoutConstraint activateConstraints:@[
            [badges.leadingAnchor constraintEqualToAnchor:badgeCol.leadingAnchor],
            [badges.trailingAnchor constraintLessThanOrEqualToAnchor:badgeCol.trailingAnchor],
            [badges.topAnchor constraintEqualToAnchor:badgeCol.topAnchor],
            [badges.bottomAnchor constraintEqualToAnchor:badgeCol.bottomAnchor],
        ]];
        if (group.isOtherSummary) {
            [badges addArrangedSubview:AZFixedSize([self badge:(sk ? @"OSTATNÉ" : @"OSTATNÍ") size:11
                                                             fg:AZColor(dark ? 0xF3F4F6 : 0x374151)
                                                             bg:AZColor(dark ? 0x333333 : 0xE5E7EB) radius:4], 76, 26)];
        } else if (group.items.count == 1) {
            AZTierType t = group.items[0].tier;
            [badges addArrangedSubview:AZFixedSize([self badge:AZTierDisplayName(t) size:12 fg:AZColorARGB(AZTierTextColor(t, dark))
                                                             bg:AZColorARGB(AZTierBgColor(t, dark)) radius:4], 70, 26)];
        } else {
            // Android uses 52pt badges and clips overflow; share the 114pt column instead when 3+ tiers match
            NSUInteger n = group.items.count;
            CGFloat width = MIN(52.0, floor((114.0 - 4.0 * (n - 1)) / n));
            for (AZTierResult *tr in group.items) {
                AZLabel *b = [self badge:AZTierDisplayName(tr.tier) size:10.5 fg:AZColorARGB(AZTierTextColor(tr.tier, dark))
                                      bg:AZColorARGB(AZTierBgColor(tr.tier, dark)) radius:4];
                b.adjustsFontSizeToFitWidth = YES;
                b.minimumScaleFactor = 0.5;
                [badges addArrangedSubview:AZFixedSize(b, width, 24)];
            }
        }
        [row addArrangedSubview:badgeCol];

        // 2. Price + promo column
        UIStackView *priceCol = [UIStackView new];
        priceCol.axis = UILayoutConstraintAxisVertical;
        priceCol.layoutMarginsRelativeArrangement = YES;
        priceCol.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 10, 0, 0);
        AZLabel *priceLabel = [AZLabel labelWithText:group.finalPriceFormatted size:15.5 bold:YES color:_priceColor];
        priceLabel.numberOfLines = 1;
        priceLabel.adjustsFontSizeToFitWidth = YES;
        priceLabel.minimumScaleFactor = 0.7;
        [priceCol addArrangedSubview:priceLabel];
        AZPromoItem *promo = group.selectedPromo;
        if (promo) {
            NSString *label;
            UIColor *color;
            switch (promo.promoType) {
                case AZPromoAlzaPlus: label = @"★ S AlzaPlus+"; color = AZColor(0x2563EB); break;
                case AZPromoCoupon: label = [@"🏷 " stringByAppendingString:promo.discountCouponCode ?: @"Kupón"]; color = AZColor(kGreen); break;
                case AZPromoCashback: label = @"💰 Cashback"; color = AZColor(0xF59E0B); break;
                case AZPromoTradeIn: label = sk ? @"🔄 Výkupný bonus" : @"🔄 Výkupní bonus"; color = AZColor(0x8B5CF6); break;
                default: label = promo.name; color = _textMuted; break;
            }
            AZLabel *promoLabel = [AZLabel labelWithText:label size:10.5 bold:NO color:color];
            promoLabel.numberOfLines = 2;
            [priceCol addArrangedSubview:promoLabel];
        }
        [row addArrangedSubview:priceCol];

        // 3. Discount pill
        NSNumber *disc = group.discountPercent;
        AZLabel *discView;
        if (disc && disc.doubleValue >= 0.5) {
            discView = [self discountPill:disc.doubleValue size:11.5];
        } else {
            discView = [AZLabel labelWithText:@"—" size:13 bold:NO color:_textMuted];
            discView.textAlignment = NSTextAlignmentCenter;
        }
        [row addArrangedSubview:AZFixedSize(discView, 68, 24)];
        [_content addArrangedSubview:row];
    }

    if (highestCompare && highestCompare.doubleValue > 0) {
        AZLabel *compare = [AZLabel new];
        compare.attributedText = [self strike:[(sk ? @"Pôvodná cena: " : @"Původní cena: ") stringByAppendingString:[_data formatPrice:highestCompare.doubleValue]]
                                        color:_textMuted size:11.5];
        compare.insets = UIEdgeInsetsMake(6, 0, 2, 0);
        [_content addArrangedSubview:compare];
    }
}

- (UIButton *)chip:(NSString *)title active:(BOOL)active action:(SEL)action {
    BOOL dark = self.dark;
    UIColor *activeText = AZColor(kGreen);
    UIButton *b = AZButton(title, AZFont(11, YES),
                           active ? activeText : AZColor(dark ? 0x9CA3AF : 0x4B5563),
                           active ? AZColorARGB(dark ? 0x1A00A651 : 0xFFE6F6EE) : AZColor(dark ? 0x2A2A2A : 0xF3F4F6),
                           12, NSDirectionalEdgeInsetsMake(5, 10, 5, 10), active ? activeText : nil);
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIButton *)actionButton:(NSString *)title color:(UIColor *)color action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font = AZFont(13, YES);
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.75;
    b.backgroundColor = color;
    b.layer.cornerRadius = 8;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)toggleAlzaPlus { [AZCore setAlzaPlusPromosEnabled:!AZCore.isAlzaPlusPromosEnabled]; [self render]; }
- (void)toggleCashback { [AZCore setCashbackPromosEnabled:!AZCore.isCashbackPromosEnabled]; [self render]; }
- (void)toggleTradeIn { [AZCore setTradeInPromosEnabled:!AZCore.isTradeInPromosEnabled]; [self render]; }

// MARK: Copy actions

- (NSString *)productUrl {
    return [AZCore productURLForId:_commodityId];
}

- (void)copyOffer {
    if (!_data) return;
    AZCopyToPasteboard([_data offerTextWithProductName:[self productName] sk:self.sk]);
    AZShowToast(self.sk ? @"Skopírované do schránky" : @"Zkopírováno do schránky");
}

- (void)copyLink {
    NSString *original = [self productUrl];
    NSString *link = [AZCore rewriteUrlToFxAlzaIfEnabled:original];
    BOOL rewritten = ![link isEqualToString:original];
    AZCopyToPasteboard(link);
    BOOL sk = self.sk;
    AZShowToast(rewritten ? (sk ? @"FxAlza odkaz skopírovaný do schránky" : @"FxAlza odkaz zkopírován do schránky")
                          : (sk ? @"Odkaz skopírovaný do schránky" : @"Odkaz zkopírován do schránky"));
}

@end
