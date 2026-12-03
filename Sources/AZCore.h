// Shared state, preferences, market detection and link processing.
// iOS port of AlzaPriceChartInjector (state/prefs/link parts) from mmenzyns/morphe-patches.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const AZSettingsDidChangeNotification;
// userInfo[@"commodityId"] = NSString
extern NSString *const AZProductInfoDidChangeNotification;
/// NSUserDefaults key of Alza's own Alzee bubble visibility preference (Kotlin ChatButtonLocalRepository).
extern NSString *const AZAlzeeVisibilityDefaultsKey;
/// NSUserDefaults suite of the tweak's own settings.
extern NSString *const AZTweakDefaultsSuiteName;

typedef NS_ENUM(NSInteger, AZChartMode) {
    AZChartModeOff = 0,     // Graf úplně vypnutý
    AZChartModeLarge = 1,   // Velký graf (s možností sbalit)
    AZChartModeCompact = 2, // Kompaktní graf (skryje HomeCredit)
};

/// Information about a product captured from the app's own network traffic.
@interface AZProductInfo : NSObject
@property (nonatomic, copy, readonly) NSString *commodityId;
@property (nonatomic, copy, nullable) NSString *name;
@property (nonatomic, copy, nullable) NSString *primaryPriceText;
@property (nonatomic, copy, nullable) NSString *headerText;
@property (nonatomic) BOOL hasDiscountBox;
@end

@interface AZCore : NSObject

// MARK: Preferences
+ (AZChartMode)chartMode;
+ (void)setChartMode:(AZChartMode)mode;
+ (BOOL)isChartVisible;
+ (BOOL)isCompactMode;
+ (BOOL)isLargeChartCollapsed;
+ (void)setLargeChartCollapsed:(BOOL)collapsed;
+ (BOOL)isBenefitPricesButtonVisible;
+ (void)setBenefitPricesButtonVisible:(BOOL)visible;
+ (BOOL)isFxAlzaLinksEnabled;
+ (void)setFxAlzaLinksEnabled:(BOOL)enabled;
+ (BOOL)isCleanSharedLinksEnabled;
+ (void)setCleanSharedLinksEnabled:(BOOL)enabled;
+ (BOOL)isAlzaPlusPromosEnabled;
+ (void)setAlzaPlusPromosEnabled:(BOOL)enabled;
+ (BOOL)isCashbackPromosEnabled;
+ (void)setCashbackPromosEnabled:(BOOL)enabled;
+ (BOOL)isTradeInPromosEnabled;
+ (void)setTradeInPromosEnabled:(BOOL)enabled;
/// Vertical offset of the floating product dock below the top safe area (points).
+ (CGFloat)dockOffset;
+ (void)setDockOffset:(CGFloat)offset;
/// Product panel embedded in the page content (scrolls with it) instead of floating over the page.
+ (BOOL)isProductPanelEmbedded;
+ (void)setProductPanelEmbedded:(BOOL)embedded;

// MARK: App tweaks (upstream "Hide Alzee", "Startup & Animation Tweaks", AlzaPlus+ referral dialog)
/// Hides the floating Alzee assistant bubble. Off by default.
+ (BOOL)isAlzeeHidden;
+ (void)setAlzeeHidden:(BOOL)hidden;
/// Skips Alza's seasonal (Christmas) splash screen. Off by default.
+ (BOOL)isChristmasSplashSkipped;
+ (void)setChristmasSplashSkipped:(BOOL)skipped;
/// Alza's own seasonal splash flag as seen at the last app start; the setting is offered only then.
+ (BOOL)isChristmasModeActive;
/// Animation duration multiplier: 1 = Alza default, 0.5 = 2× faster, 0.25 = 4× faster, 0 = off.
+ (double)animationDurationScale;
+ (void)setAnimationDurationScale:(double)scale;
/// Filters a boolean Alza reads from Firebase Remote Config (isChristmasModeEnabled, isMagicButtonHideEnabled).
+ (BOOL)filterRemoteConfigBool:(BOOL)value forKey:(NSString *)key;
/// Alza's own "Příště se neptat" choice of the AlzaPlus+ referral share dialog, read from the given
/// NSUserDefaults (Kotlin ProductDetailReferralSettingsPersistence, key "productDetailReferralShare").
/// nil when no stored choice exists in any of them.
+ (nullable NSNumber *)referralShareDialogShownInDefaults:(NSArray<NSUserDefaults *> *)candidates;
/// Writes the choice back in the format found; NO when no stored choice exists.
+ (BOOL)setReferralShareDialogShown:(BOOL)shown inDefaults:(NSArray<NSUserDefaults *> *)candidates;

// MARK: Market / country detection
+ (BOOL)isSlovak;
+ (NSString *)detectedDomain;   // "alza.cz" / "alza.sk"
+ (NSString *)detectedCurrency; // "Kč" / "€"
+ (BOOL)isCountrySupported;
/// Inspects an Alza API/web URL for country hints (country= query, TLD).
+ (void)noteMarketFromAlzaURL:(NSURL *)url;
/// Inspects a formatted price ("20 990,-", "1 234,56 €") for currency hints.
+ (void)noteMarketFromPriceText:(nullable NSString *)text;

// MARK: Products
+ (AZProductInfo *)productInfoForId:(NSString *)commodityId;
+ (void)setProductName:(nullable NSString *)name forId:(NSString *)commodityId onlyIfEmpty:(BOOL)onlyIfEmpty;
/// Records the app's price box; the discount box flag follows Android's extractPriceTagInfo keyword rules.
+ (void)updateProductId:(NSString *)commodityId
       primaryPriceText:(nullable NSString *)primaryPrice
             headerText:(nullable NSString *)headerText
       comparePriceText:(nullable NSString *)comparePrice;
+ (BOOL)priceTagIndicatesDiscountWithHeader:(nullable NSString *)headerText comparePrice:(nullable NSString *)comparePrice;
/// https://www.alza.cz/a-d<ID>.htm for the detected market.
+ (NSString *)productURLForId:(NSString *)commodityId;

// MARK: Links
+ (NSString *)rewriteUrlToFxAlzaIfEnabled:(NSString *)text;
+ (NSString *)processSharedText:(NSString *)text;
/// AlzaPlus+ referral dialog preview: fxalza link and, with clean links on, without the
/// "Odesláno z aplikace Alza:" label, matching what the share sheet hook actually sends. Keeps the
/// referral message itself.
+ (NSString *)processReferralPreviewText:(NSString *)text;
/// Set while the tweak itself writes to the pasteboard so the pasteboard hook leaves it alone.
@property (class, nonatomic) BOOL suppressPasteboardProcessing;

@end

// MARK: Helpers
long long AZRound(double value); // java.lang.Math.round
void AZLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
/// Last log lines (for the diagnostics report users can copy from the settings dialog).
NSArray<NSString *> *AZRecentLog(void);

NS_ASSUME_NONNULL_END
