#import "AZSettingsViewController.h"
#import "AZAppTweaks.h"
#import "AZDiagnostics.h"
#import "AZCore.h"
#import "AZDraw.h"

static const uint32_t kGreen = 0x00A651;
// Animation duration multipliers of the "Rýchlosť animácií" segments (upstream AlzaUiTweaksPatch)
static const double kAnimationScales[] = {1.0, 0.5, 0.25, 0.0};

@implementation AZSettingsViewController {
    NSArray<UIButton *> *_segments;
    NSArray<UIButton *> *_animationSegments;
    AZLabel *_chartDesc;
    UIColor *_textNormal, *_textMuted;
}

+ (void)presentIfNeeded {
    UIViewController *top = AZTopViewController();
    if (!top || [top isKindOfClass:self]) return;
    [[self new] presentFromTopViewController];
}

- (void)buildContent {
    BOOL dark = self.dark, sk = self.sk;
    _textNormal = AZColor(dark ? 0xF3F4F6 : 0x111827);
    _textMuted = AZColor(dark ? 0x8E8E93 : 0x6B7280);
    UIStackView *stack = self.contentStack;

    // 1. Header
    UIStackView *header = [UIStackView new];
    header.axis = UILayoutConstraintAxisHorizontal;
    header.alignment = UIStackViewAlignmentCenter;
    AZLabel *title = [AZLabel labelWithText:@"FxAlza" size:15 bold:YES color:AZColor(kGreen)];
    [title setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [header addArrangedSubview:title];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"✕" forState:UIControlStateNormal];
    [close setTitleColor:_textMuted forState:UIControlStateNormal];
    close.titleLabel.font = AZFont(17, YES);
    [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [header addArrangedSubview:close];
    [stack addArrangedSubview:header];

    // 2. Price history (3-state segmented control: Vypnuto / Velký / Kompaktní)
    [stack addArrangedSubview:[self dividerWithVerticalMargin:12]];
    [stack addArrangedSubview:[AZLabel labelWithText:(sk ? @"Graf cenovej histórie" : @"Graf historie cen") size:14 bold:YES color:_textNormal]];
    NSArray *chartTitles = sk ? @[@"Vypnutý", @"Veľký", @"Kompaktný"] : @[@"Vypnuto", @"Velký", @"Kompaktní"];
    NSArray<UIButton *> *chartButtons;
    [stack addArrangedSubview:AZSpacer(8)];
    [stack addArrangedSubview:[self segmentedControlWithTitles:chartTitles action:@selector(segmentTapped:) buttons:&chartButtons]];
    _segments = chartButtons;
    [stack addArrangedSubview:AZSpacer(6)];
    _chartDesc = [AZLabel labelWithText:nil size:12 bold:NO color:_textMuted];
    _chartDesc.insets = UIEdgeInsetsMake(0, 0, 4, 0);
    [stack addArrangedSubview:_chartDesc];
    [self updateSegments];

    // 3. Benefit prices button
    [stack addArrangedSubview:[self dividerWithVerticalMargin:12]];
    [stack addArrangedSubview:[self switchRowWithTitle:(sk ? @"Cenníky Alzy" : @"Ceníky Alzy")
                                           description:nil
                                                    on:AZCore.isBenefitPricesButtonVisible
                                                action:@selector(benefitChanged:)]];
    [stack addArrangedSubview:[self dividerWithVerticalMargin:8]];
    [stack addArrangedSubview:[self switchRowWithTitle:@"Panel v obsahu stránky"
                                           description:(sk ? @"Graf a cenníky sú súčasťou stránky produktu a posúvajú sa s ňou. Vypnuté: plávajúci panel, ktorý sa dá potiahnuť."
                                                           : @"Graf a ceníky jsou součástí stránky produktu a posouvají se s ní. Vypnuto: plovoucí panel, který lze přetáhnout.")
                                                    on:AZCore.isProductPanelEmbedded
                                                action:@selector(embeddedChanged:)]];

    // 4. FxAlza & clean links
    [stack addArrangedSubview:[self dividerWithVerticalMargin:12]];
    [stack addArrangedSubview:[self switchRowWithTitle:(sk ? @"Odkazy cez fxalza.cz" : @"Odkazy přes fxalza.cz")
                                           description:nil
                                                    on:AZCore.isFxAlzaLinksEnabled
                                                action:@selector(fxChanged:)]];
    [stack addArrangedSubview:[self dividerWithVerticalMargin:8]];
    [stack addArrangedSubview:[self switchRowWithTitle:(sk ? @"Čisté odkazy pri zdieľaní" : @"Čisté odkazy při sdílení")
                                           description:(sk ? @"Odstráni reklamný text 'Odoslané z aplikácie Alza' pri zdieľaní alebo kopírovaní odkazu."
                                                           : @"Odstraní reklamní text 'Odesláno z aplikace Alza' při sdílení nebo kopírování odkazu.")
                                                    on:AZCore.isCleanSharedLinksEnabled
                                                action:@selector(cleanChanged:)]];

    // 5. AlzaPlus+ referral dialog: only when Alza has stored a choice ("Příště se neptat" or the code toggle)
    NSNumber *referralShown = [AZCore referralShareDialogShownInDefaults:AZAppDefaults()];
    if (referralShown) {
        [stack addArrangedSubview:[self dividerWithVerticalMargin:8]];
        [stack addArrangedSubview:[self switchRowWithTitle:(sk ? @"Ponúkať zdieľanie kódu AlzaPlus+" : @"Nabízet sdílení kódu AlzaPlus+")
                                               description:(sk ? @"Pri zdieľaní produktu zobrazí okno s ponukou pridať kód AlzaPlus+. Vypnutie zodpovedá voľbe „Nabudúce sa nepýtať“. Zmena sa prejaví po reštarte aplikácie."
                                                               : @"Při sdílení produktu zobrazí okno s nabídkou přidat kód AlzaPlus+. Vypnutí odpovídá volbě „Příště se neptat“. Změna se projeví po restartu aplikace.")
                                                        on:referralShown.boolValue
                                                    action:@selector(referralChanged:)]];
    }

    // 6. Alzee assistant bubble
    [stack addArrangedSubview:[self dividerWithVerticalMargin:12]];
    [stack addArrangedSubview:[self switchRowWithTitle:(sk ? @"Skryť asistenta Alzee" : @"Skrýt asistenta Alzee")
                                           description:(sk ? @"Skryje plávajúcu bublinu AI asistenta v katalógu a objednávkach. Ak bublina nezmizne hneď, reštartujte aplikáciu."
                                                           : @"Skryje plovoucí bublinu AI asistenta v katalogu a objednávkách. Pokud bublina nezmizí hned, restartujte aplikaci.")
                                                    on:AZCore.isAlzeeHidden
                                                action:@selector(alzeeChanged:)]];

    // 7. Seasonal splash (only while Alza's Christmas mode was on at the last start) and animation speed
    [stack addArrangedSubview:[self dividerWithVerticalMargin:12]];
    if (AZCore.isChristmasModeActive) {
        [stack addArrangedSubview:[self switchRowWithTitle:(sk ? @"Preskočiť vianočnú úvodnú obrazovku" : @"Přeskočit vánoční úvodní obrazovku")
                                               description:nil
                                                        on:AZCore.isChristmasSplashSkipped
                                                    action:@selector(splashChanged:)]];
        [stack addArrangedSubview:[self dividerWithVerticalMargin:8]];
    }
    [stack addArrangedSubview:[AZLabel labelWithText:(sk ? @"Rýchlosť animácií" : @"Rychlost animací") size:14 bold:YES color:_textNormal]];
    NSArray *animTitles = sk ? @[@"Normálna", @"2× rýchlo", @"4× rýchlo", @"Vypnuté"] : @[@"Normální", @"2× rychle", @"4× rychle", @"Vypnuto"];
    NSArray<UIButton *> *animButtons;
    [stack addArrangedSubview:AZSpacer(8)];
    [stack addArrangedSubview:[self segmentedControlWithTitles:animTitles action:@selector(animationTapped:) buttons:&animButtons]];
    _animationSegments = animButtons;
    [stack addArrangedSubview:AZSpacer(6)];
    [stack addArrangedSubview:[AZLabel labelWithText:(sk ? @"Zrýchli animácie v aplikácii, napr. otváranie a zatváranie produktov. Prejaví sa hneď."
                                                         : @"Zrychlí animace v aplikaci, např. otevírání a zavírání produktů. Projeví se hned.")
                                                size:12 bold:NO color:_textMuted]];
    [self updateAnimationSegments];

    // Diagnostics for placement problems
    [stack addArrangedSubview:[self dividerWithVerticalMargin:12]];
    UIButton *diag = AZButton((sk ? @"Kopírovať diagnostiku" : @"Kopírovat diagnostiku"), AZFont(12, YES), AZColor(kGreen), nil, 0,
                              NSDirectionalEdgeInsetsMake(8, 0, 0, 0), nil);
    diag.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [diag addTarget:self action:@selector(copyDiagnostics) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:diag];
}

/// Report about the Alza screen under this dialog, for placement problems (pasted back to the developer).
- (void)copyDiagnostics {
    UIViewController *screen = AZLeafViewController(self.presentingViewController, NO);
    AZCopyToPasteboard(AZDiagnosticsReport(screen));
    AZShowToast(self.sk ? @"Diagnostika skopírovaná do schránky" : @"Diagnostika zkopírována do schránky");
}

- (UIView *)switchRowWithTitle:(NSString *)title description:(nullable NSString *)description on:(BOOL)on action:(SEL)action {
    UIStackView *row = [UIStackView new];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    UIStackView *text = [UIStackView new];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 2;
    [text addArrangedSubview:[AZLabel labelWithText:title size:14 bold:YES color:_textNormal]];
    if (description) [text addArrangedSubview:[AZLabel labelWithText:description size:12 bold:NO color:_textMuted]];
    [row addArrangedSubview:text];
    UISwitch *sw = [UISwitch new];
    sw.on = on;
    sw.onTintColor = AZColor(kGreen);
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [sw setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [sw setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:sw];
    return row;
}

/// Rounded 3/4-way selector (Android segmented row); buttons are tagged with their index.
- (UIView *)segmentedControlWithTitles:(NSArray<NSString *> *)titles action:(SEL)action buttons:(NSArray<UIButton *> **)buttonsOut {
    UIStackView *segment = [UIStackView new];
    segment.axis = UILayoutConstraintAxisHorizontal;
    segment.distribution = UIStackViewDistributionFillEqually;
    segment.spacing = 2;
    segment.layoutMarginsRelativeArrangement = YES;
    segment.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(3, 3, 3, 3);
    UIView *segmentBg = [UIView new];
    segmentBg.backgroundColor = AZColor(self.dark ? 0x262626 : 0xE5E5EA);
    segmentBg.layer.cornerRadius = 8;
    segmentBg.translatesAutoresizingMaskIntoConstraints = NO;
    [segment insertSubview:segmentBg atIndex:0];
    [NSLayoutConstraint activateConstraints:@[
        [segmentBg.leadingAnchor constraintEqualToAnchor:segment.leadingAnchor],
        [segmentBg.trailingAnchor constraintEqualToAnchor:segment.trailingAnchor],
        [segmentBg.topAnchor constraintEqualToAnchor:segment.topAnchor],
        [segmentBg.bottomAnchor constraintEqualToAnchor:segment.bottomAnchor],
        [segment.heightAnchor constraintEqualToConstant:36],
    ]];
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        [b setTitle:titles[i] forState:UIControlStateNormal];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.75;
        b.tag = (NSInteger)i;
        b.layer.cornerRadius = 6;
        [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
        [segment addArrangedSubview:b];
        [buttons addObject:b];
    }
    *buttonsOut = buttons;
    return segment;
}

- (void)styleSegments:(NSArray<UIButton *> *)buttons activeIndex:(NSInteger)activeIndex {
    for (UIButton *b in buttons) {
        BOOL active = b.tag == activeIndex;
        b.backgroundColor = active ? AZColor(kGreen) : UIColor.clearColor;
        [b setTitleColor:(active ? UIColor.whiteColor : AZColor(self.dark ? 0x9CA3AF : 0x4B5563)) forState:UIControlStateNormal];
        b.titleLabel.font = AZFont(13, active);
    }
}

- (void)updateSegments {
    BOOL sk = self.sk;
    AZChartMode mode = AZCore.chartMode;
    [self styleSegments:_segments activeIndex:mode];
    // Off needs no explanation (the label is hidden)
    switch (mode) {
        case AZChartModeOff:
            _chartDesc.text = nil;
            break;
        case AZChartModeLarge:
            _chartDesc.text = sk ? @"Veľký graf s možnosťou zbalenia." : @"Velký graf s možností sbalení.";
            break;
        case AZChartModeCompact:
            _chartDesc.text = sk ? @"Nahradenie HomeCredit ponuky kompaktným grafom cien."
                                 : @"Nahrazení HomeCredit nabídky kompaktním grafem cen.";
            break;
    }
    _chartDesc.hidden = _chartDesc.text.length == 0;
}

- (void)updateAnimationSegments {
    double current = AZCore.animationDurationScale;
    NSInteger active = 0;
    for (NSInteger i = 0; i < (NSInteger)(sizeof(kAnimationScales) / sizeof(kAnimationScales[0])); i++) {
        if (fabs(kAnimationScales[i] - current) < 0.001) active = i;
    }
    [self styleSegments:_animationSegments activeIndex:active];
}

- (void)segmentTapped:(UIButton *)sender {
    [AZCore setChartMode:(AZChartMode)sender.tag];
    [self updateSegments];
}

- (void)embeddedChanged:(UISwitch *)sw {
    [AZCore setProductPanelEmbedded:sw.on];
}

- (void)benefitChanged:(UISwitch *)sw {
    [AZCore setBenefitPricesButtonVisible:sw.on];
}

- (void)fxChanged:(UISwitch *)sw {
    [AZCore setFxAlzaLinksEnabled:sw.on];
}

- (void)cleanChanged:(UISwitch *)sw {
    [AZCore setCleanSharedLinksEnabled:sw.on];
}

- (void)referralChanged:(UISwitch *)sw {
    if (![AZCore setReferralShareDialogShown:sw.on inDefaults:AZAppDefaults()]) {
        sw.on = !sw.on;
        AZShowToast(self.sk ? @"Nastavenie sa nepodarilo uložiť" : @"Nastavení se nepodařilo uložit");
    }
}

- (void)alzeeChanged:(UISwitch *)sw {
    [AZCore setAlzeeHidden:sw.on];
    AZAlzeeSettingDidChange();
}

- (void)splashChanged:(UISwitch *)sw {
    [AZCore setChristmasSplashSkipped:sw.on];
}

- (void)animationTapped:(UIButton *)sender {
    [AZCore setAnimationDurationScale:kAnimationScales[sender.tag]];
    [self updateAnimationSegments];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
