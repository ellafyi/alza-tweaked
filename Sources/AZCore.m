#import "AZCore.h"
#if __APPLE__
#import <os/log.h>
#endif

NSString *const AZSettingsDidChangeNotification = @"AZSettingsDidChangeNotification";
NSString *const AZProductInfoDidChangeNotification = @"AZProductInfoDidChangeNotification";
NSString *const AZAlzeeVisibilityDefaultsKey = @"button_visibility_key";

NSString *const AZTweakDefaultsSuiteName = @"com.ellafyi.alzatweak";
static NSString *const kPrefChartMode = @"chart_display_mode";
static NSString *const kPrefLargeCollapsed = @"large_chart_collapsed";
static NSString *const kPrefShowBenefitPrices = @"show_benefit_prices";
static NSString *const kPrefUseFxAlza = @"use_fxalza_links";
static NSString *const kPrefCleanSharedLinks = @"clean_shared_links";
static NSString *const kPrefPromoAlzaPlus = @"benefit_promo_alzaplus";
static NSString *const kPrefPromoCashback = @"benefit_promo_cashback";
static NSString *const kPrefPromoTradeIn = @"benefit_promo_trade_in";
static NSString *const kPrefDockOffset = @"dock_offset";
static NSString *const kPrefPanelEmbedded = @"panel_embedded";
static NSString *const kPrefHideAlzee = @"hide_alzee_button";
static NSString *const kPrefSkipChristmasSplash = @"skip_christmas_splash";
static NSString *const kPrefChristmasModeActive = @"christmas_mode_active";
static NSString *const kPrefAnimationScale = @"animation_speed_scale";

// Alza's Firebase Remote Config flags (same keys as the Android app's shared Kotlin core)
static NSString *const kRemoteChristmasMode = @"isChristmasModeEnabled";
static NSString *const kRemoteMagicButtonHide = @"isMagicButtonHideEnabled";
// Alza's own referral dialog settings (Kotlin ProductDetailReferralSettingsPersistence)
static NSString *const kReferralKey = @"productDetailReferralShare";
static NSString *const kReferralDoNotAskAgain = @"doNotAskAgain";

static NSMutableArray<NSString *> *sRecentLog;

void AZLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
#if __APPLE__
    os_log(OS_LOG_DEFAULT, "[AlzaTweak] %{public}@", msg);
#else
    NSLog(@"[AlzaTweak] %@", msg);
#endif
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sRecentLog = [NSMutableArray array]; });
    @synchronized (sRecentLog) {
        [sRecentLog addObject:msg];
        if (sRecentLog.count > 150) [sRecentLog removeObjectAtIndex:0];
    }
}

NSArray<NSString *> *AZRecentLog(void) {
    if (!sRecentLog) return @[];
    @synchronized (sRecentLog) { return [sRecentLog copy]; }
}

long long AZRound(double value) {
    // java.lang.Math.round semantics: floor(x + 0.5)
    return (long long)floor(value + 0.5);
}

// MARK: - AZProductInfo

@interface AZProductInfo ()
@property (nonatomic, copy, readwrite) NSString *commodityId;
@end

@implementation AZProductInfo
@end

// MARK: - AZCore

static NSString *sExplicitCurrency; // "€" / "Kč" / nil
static NSString *sDetectedDomain;   // "alza.sk" / "alza.cz" / nil
static BOOL sIsCountrySupported = YES;
static BOOL sSuppressPasteboard;
static NSMutableDictionary<NSString *, AZProductInfo *> *sProducts;

@implementation AZCore

+ (NSUserDefaults *)defaults {
    static NSUserDefaults *d;
    static dispatch_once_t once;
#ifdef GNUSTEP // off-device tests
    dispatch_once(&once, ^{ d = NSUserDefaults.standardUserDefaults; });
#else
    dispatch_once(&once, ^{ d = [[NSUserDefaults alloc] initWithSuiteName:AZTweakDefaultsSuiteName]; });
#endif
    return d;
}

+ (BOOL)boolForKey:(NSString *)key fallback:(BOOL)fallback {
    id v = [self.defaults objectForKey:key];
    return v ? [v boolValue] : fallback;
}

+ (void)setBool:(BOOL)value forKey:(NSString *)key {
    [self.defaults setBool:value forKey:key];
    [self postSettingsChanged];
}

+ (void)postSettingsChanged {
    dispatch_block_t post = ^{
        [NSNotificationCenter.defaultCenter postNotificationName:AZSettingsDidChangeNotification object:nil];
    };
    if (NSThread.isMainThread) post(); else dispatch_async(dispatch_get_main_queue(), post);
}

// MARK: Preferences

+ (AZChartMode)chartMode {
    id v = [self.defaults objectForKey:kPrefChartMode];
    if (!v) return AZChartModeLarge;
    NSInteger m = [v integerValue];
    return (m >= AZChartModeOff && m <= AZChartModeCompact) ? (AZChartMode)m : AZChartModeLarge;
}

+ (void)setChartMode:(AZChartMode)mode {
    [self.defaults setInteger:mode forKey:kPrefChartMode];
    [self postSettingsChanged];
}

+ (BOOL)isChartVisible { return self.chartMode != AZChartModeOff; }
+ (BOOL)isCompactMode { return self.chartMode == AZChartModeCompact; }

// The large chart floats over the product page, so it starts collapsed until the user expands it once.
+ (BOOL)isLargeChartCollapsed { return [self boolForKey:kPrefLargeCollapsed fallback:YES]; }
+ (void)setLargeChartCollapsed:(BOOL)collapsed { [self.defaults setBool:collapsed forKey:kPrefLargeCollapsed]; }

+ (BOOL)isBenefitPricesButtonVisible { return [self boolForKey:kPrefShowBenefitPrices fallback:YES]; }
+ (void)setBenefitPricesButtonVisible:(BOOL)visible { [self setBool:visible forKey:kPrefShowBenefitPrices]; }
+ (BOOL)isFxAlzaLinksEnabled { return [self boolForKey:kPrefUseFxAlza fallback:YES]; }
+ (void)setFxAlzaLinksEnabled:(BOOL)enabled { [self setBool:enabled forKey:kPrefUseFxAlza]; }
+ (BOOL)isCleanSharedLinksEnabled { return [self boolForKey:kPrefCleanSharedLinks fallback:YES]; }
+ (void)setCleanSharedLinksEnabled:(BOOL)enabled { [self setBool:enabled forKey:kPrefCleanSharedLinks]; }
+ (BOOL)isAlzaPlusPromosEnabled { return [self boolForKey:kPrefPromoAlzaPlus fallback:YES]; }
+ (void)setAlzaPlusPromosEnabled:(BOOL)enabled { [self setBool:enabled forKey:kPrefPromoAlzaPlus]; }
+ (BOOL)isCashbackPromosEnabled { return [self boolForKey:kPrefPromoCashback fallback:YES]; }
+ (void)setCashbackPromosEnabled:(BOOL)enabled { [self setBool:enabled forKey:kPrefPromoCashback]; }
+ (BOOL)isTradeInPromosEnabled { return [self boolForKey:kPrefPromoTradeIn fallback:YES]; }
+ (void)setTradeInPromosEnabled:(BOOL)enabled { [self setBool:enabled forKey:kPrefPromoTradeIn]; }

+ (CGFloat)dockOffset {
    id v = [self.defaults objectForKey:kPrefDockOffset];
    return v ? (CGFloat)[v doubleValue] : 8.0; // below the navigation bar (the screen's safe area)
}

+ (void)setDockOffset:(CGFloat)offset { [self.defaults setDouble:offset forKey:kPrefDockOffset]; }

+ (BOOL)suppressPasteboardProcessing { return sSuppressPasteboard; }
+ (void)setSuppressPasteboardProcessing:(BOOL)value { sSuppressPasteboard = value; }

+ (BOOL)isProductPanelEmbedded { return [self boolForKey:kPrefPanelEmbedded fallback:YES]; }
+ (void)setProductPanelEmbedded:(BOOL)embedded { [self setBool:embedded forKey:kPrefPanelEmbedded]; }

// MARK: App tweaks

+ (BOOL)isAlzeeHidden { return [self boolForKey:kPrefHideAlzee fallback:NO]; }
+ (void)setAlzeeHidden:(BOOL)hidden { [self setBool:hidden forKey:kPrefHideAlzee]; }
+ (BOOL)isChristmasSplashSkipped { return [self boolForKey:kPrefSkipChristmasSplash fallback:NO]; }
+ (void)setChristmasSplashSkipped:(BOOL)skipped { [self setBool:skipped forKey:kPrefSkipChristmasSplash]; }
+ (BOOL)isChristmasModeActive { return [self boolForKey:kPrefChristmasModeActive fallback:NO]; }

+ (double)animationDurationScale {
    id v = [self.defaults objectForKey:kPrefAnimationScale];
    double scale = v ? [v doubleValue] : 1.0;
    return (scale >= 0 && scale <= 1.0) ? scale : 1.0;
}

+ (void)setAnimationDurationScale:(double)scale {
    [self.defaults setDouble:scale forKey:kPrefAnimationScale];
    [self postSettingsChanged];
}

+ (BOOL)filterRemoteConfigBool:(BOOL)value forKey:(NSString *)key {
    if ([key isEqualToString:kRemoteChristmasMode]) {
        // Remember Alza's own value so the setting is offered only while the seasonal splash is active.
        if ([self boolForKey:kPrefChristmasModeActive fallback:NO] != value) {
            [self.defaults setBool:value forKey:kPrefChristmasModeActive];
        }
        return value && !self.isChristmasSplashSkipped;
    }
    if ([key isEqualToString:kRemoteMagicButtonHide]) {
        // Bubble visible = !flag || visibilityPref: hiding needs the flag on so the (overridden) pref counts.
        return value || self.isAlzeeHidden;
    }
    return value;
}

/// Stored referral choice: multiplatform-settings serialization ("productDetailReferralShare.doNotAskAgain")
/// or a JSON string/data under "productDetailReferralShare".
+ (nullable NSNumber *)referralDoNotAskAgainIn:(NSUserDefaults *)d jsonObject:(NSMutableDictionary **)jsonOut {
    id flat = [d objectForKey:[NSString stringWithFormat:@"%@.%@", kReferralKey, kReferralDoNotAskAgain]];
    if ([flat isKindOfClass:NSNumber.class]) return flat;
    id stored = [d objectForKey:kReferralKey];
    NSData *data = [stored isKindOfClass:NSString.class] ? [stored dataUsingEncoding:NSUTF8StringEncoding]
                 : ([stored isKindOfClass:NSData.class] ? stored : nil);
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL] : nil;
    if (![json isKindOfClass:NSDictionary.class] || ![json[kReferralDoNotAskAgain] isKindOfClass:NSNumber.class]) return nil;
    if (jsonOut) *jsonOut = json;
    return json[kReferralDoNotAskAgain];
}

+ (NSNumber *)referralShareDialogShownInDefaults:(NSArray<NSUserDefaults *> *)candidates {
    for (NSUserDefaults *d in candidates) {
        NSNumber *dontAsk = [self referralDoNotAskAgainIn:d jsonObject:NULL];
        if (dontAsk) return @(!dontAsk.boolValue);
    }
    return nil;
}

+ (BOOL)setReferralShareDialogShown:(BOOL)shown inDefaults:(NSArray<NSUserDefaults *> *)candidates {
    for (NSUserDefaults *d in candidates) {
        NSMutableDictionary *json = nil;
        if (![self referralDoNotAskAgainIn:d jsonObject:&json]) continue;
        if (!json) {
            [d setBool:!shown forKey:[NSString stringWithFormat:@"%@.%@", kReferralKey, kReferralDoNotAskAgain]];
            return YES;
        }
        json[kReferralDoNotAskAgain] = @(!shown);
        NSData *data = [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL];
        if (!data) return NO;
        id stored = [d objectForKey:kReferralKey];
        [d setObject:([stored isKindOfClass:NSString.class] ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : data)
              forKey:kReferralKey];
        return YES;
    }
    return NO;
}

// MARK: Market detection

+ (BOOL)isSlovakLocale {
    NSString *first = NSLocale.preferredLanguages.firstObject;
    NSString *lang = first.lowercaseString ?: @"";
    if ([lang hasPrefix:@"sk"]) return YES;
    NSString *region = [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];
    return [region caseInsensitiveCompare:@"SK"] == NSOrderedSame;
}

+ (BOOL)isSlovak {
    @synchronized (self) {
        if ([sExplicitCurrency isEqualToString:@"€"] || [sDetectedDomain isEqualToString:@"alza.sk"]) return YES;
        if ([sExplicitCurrency isEqualToString:@"Kč"] || [sDetectedDomain isEqualToString:@"alza.cz"]) return NO;
    }
    return [self isSlovakLocale];
}

+ (NSString *)detectedDomain { return self.isSlovak ? @"alza.sk" : @"alza.cz"; }
+ (NSString *)detectedCurrency { return self.isSlovak ? @"€" : @"Kč"; }

+ (BOOL)isCountrySupported {
    @synchronized (self) { return sIsCountrySupported; }
}

+ (void)setMarketSlovak:(BOOL)sk {
    @synchronized (self) {
        sExplicitCurrency = sk ? @"€" : @"Kč";
        sDetectedDomain = sk ? @"alza.sk" : @"alza.cz";
        sIsCountrySupported = YES;
    }
}

+ (void)noteMarketFromAlzaURL:(NSURL *)url {
    NSString *host = url.host.lowercaseString ?: @"";
    NSURLComponents *comps = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    for (NSURLQueryItem *item in comps.queryItems) {
        if ([item.name caseInsensitiveCompare:@"country"] != NSOrderedSame || item.value.length == 0) continue;
        NSString *c = item.value.uppercaseString;
        if ([c isEqualToString:@"SK"]) { [self setMarketSlovak:YES]; return; }
        if ([c isEqualToString:@"CZ"]) { [self setMarketSlovak:NO]; return; }
        if ([@[@"HU", @"DE", @"AT", @"GB", @"UK"] containsObject:c]) {
            @synchronized (self) { sIsCountrySupported = NO; }
            return;
        }
    }
    if ([host hasSuffix:@"alza.sk"]) { [self setMarketSlovak:YES]; return; }
    if ([host hasSuffix:@"alza.cz"] && ![host hasPrefix:@"webapi."] && ![host hasPrefix:@"api."]) {
        // webapi.alza.cz serves every market; only the storefront host is a market hint.
        [self setMarketSlovak:NO];
        return;
    }
    if ([host hasSuffix:@"alza.hu"] || [host hasSuffix:@"alza.de"] || [host hasSuffix:@"alza.at"] || [host hasSuffix:@"alza.co.uk"]) {
        @synchronized (self) { sIsCountrySupported = NO; }
    }
}

+ (void)noteMarketFromPriceText:(NSString *)text {
    if (text.length == 0) return;
    if ([text containsString:@"€"]) { [self setMarketSlovak:YES]; return; }
    if ([text containsString:@"Kč"] || [text containsString:@"Kc"] || [text hasSuffix:@",-"]) { [self setMarketSlovak:NO]; }
}

// MARK: Products

+ (AZProductInfo *)productInfoForId:(NSString *)commodityId {
    @synchronized (self) {
        if (!sProducts) sProducts = [NSMutableDictionary dictionary];
        AZProductInfo *info = sProducts[commodityId];
        if (!info) {
            info = [AZProductInfo new];
            info.commodityId = commodityId;
            sProducts[commodityId] = info;
        }
        return info;
    }
}

+ (void)postProductChanged:(NSString *)commodityId {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:AZProductInfoDidChangeNotification
                                                          object:nil
                                                        userInfo:@{@"commodityId": commodityId}];
    });
}

+ (void)setProductName:(NSString *)name forId:(NSString *)commodityId onlyIfEmpty:(BOOL)onlyIfEmpty {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0 || [trimmed caseInsensitiveCompare:@"null"] == NSOrderedSame) return;
    AZProductInfo *info = [self productInfoForId:commodityId];
    @synchronized (self) {
        if (onlyIfEmpty && info.name.length > 0) return;
        info.name = trimmed;
    }
    [self postProductChanged:commodityId];
}

+ (BOOL)priceTagIndicatesDiscountWithHeader:(NSString *)headerText comparePrice:(NSString *)comparePrice {
    // A strikethrough "before" price is always a discount box (Android: beforePrice/originalPrice)
    if (comparePrice.length) return YES;
    NSString *lower = headerText.lowercaseString;
    if (lower.length == 0) return NO;
    for (NSString *keyword in @[@"%", @"zlevn", @"zľavn", @"zlavn", @"sleva", @"zľava", @"zlava", @"akce", @"akcia",
                                @"black", @"friday", @"novin", @"nové", @"nove", @"benefit", @"hit",
                                @"výprodej", @"vyprodej", @"výpredaj", @"vypredaj", @"discount", @"action"]) {
        if ([lower containsString:keyword]) return YES;
    }
    return NO;
}

+ (void)updateProductId:(NSString *)commodityId
       primaryPriceText:(NSString *)primaryPrice
             headerText:(NSString *)headerText
       comparePriceText:(NSString *)comparePrice {
    AZProductInfo *info = [self productInfoForId:commodityId];
    BOOL hasBox = [self priceTagIndicatesDiscountWithHeader:headerText comparePrice:comparePrice];
    @synchronized (self) {
        info.primaryPriceText = primaryPrice;
        info.headerText = headerText;
        info.hasDiscountBox = hasBox;
    }
    [self postProductChanged:commodityId];
}

+ (NSString *)productURLForId:(NSString *)commodityId {
    return [NSString stringWithFormat:@"https://www.%@/a-d%@.htm", self.detectedDomain, commodityId];
}

// MARK: Links

+ (NSRegularExpression *)regex:(NSString *)pattern options:(NSRegularExpressionOptions)options {
    return [NSRegularExpression regularExpressionWithPattern:pattern options:options error:NULL];
}

+ (BOOL)isProductUrlPath:(NSString *)pathAndQuery {
    static NSRegularExpression *pathRe, *queryRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pathRe = [self regex:@"-d\\d+\\.htm(?![a-z0-9])" options:NSRegularExpressionCaseInsensitive];
        queryRe = [self regex:@"[?&]dq=\\d+" options:0];
    });
    NSString *s = pathAndQuery;
    NSRange hash = [s rangeOfString:@"#"];
    if (hash.location != NSNotFound) s = [s substringToIndex:hash.location];
    NSRange q = [s rangeOfString:@"?"];
    NSString *path = q.location != NSNotFound ? [s substringToIndex:q.location] : s;
    NSString *query = q.location != NSNotFound ? [s substringFromIndex:q.location] : @"";
    return [pathRe firstMatchInString:path options:0 range:NSMakeRange(0, path.length)] != nil
        || [queryRe firstMatchInString:query options:0 range:NSMakeRange(0, query.length)] != nil;
}

+ (NSString *)rewriteUrlToFxAlzaIfEnabled:(NSString *)text {
    if (text.length == 0 || !self.isFxAlzaLinksEnabled) return text;
    static NSRegularExpression *urlRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        urlRe = [self regex:@"https?://(?:www\\.|m\\.)?alza\\.(cz|sk)/([^\\s\"'<>]+)" options:0];
    });
    NSMutableString *result = [NSMutableString string];
    __block NSUInteger last = 0;
    [urlRe enumerateMatchesInString:text options:0 range:NSMakeRange(0, text.length)
                         usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
        [result appendString:[text substringWithRange:NSMakeRange(last, m.range.location - last)]];
        NSString *replacement = [text substringWithRange:m.range];
        NSString *path = [text substringWithRange:[m rangeAtIndex:2]];
        // fxalza.cz supports only product pages; keep categories, search etc. untouched
        if ([self isProductUrlPath:path]) {
            NSString *tld = [text substringWithRange:[m rangeAtIndex:1]];
            NSString *host = [tld caseInsensitiveCompare:@"sk"] == NSOrderedSame ? @"sk.fxalza.cz" : @"fxalza.cz";
            replacement = [NSString stringWithFormat:@"https://%@/%@", host, path];
        }
        [result appendString:replacement];
        last = NSMaxRange(m.range);
    }];
    [result appendString:[text substringFromIndex:last]];
    return result;
}

/// "Odesláno z aplikace Alza:" label Alza puts in front of shared product links (all app languages).
+ (NSRegularExpression *)sentFromAppLabelRegex {
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [self regex:@"^(?:Odesláno z aplikace Alza|Odoslané z aplikácie Alza|Sent from Alza app|Abgeschickt von der Alza-App|Alza alkalmazásból küldve|Отправлено из приложения Alza|Надіслаno з додатку Alza):\\s*"
                 options:NSRegularExpressionCaseInsensitive | NSRegularExpressionAnchorsMatchLines];
    });
    return re;
}

+ (NSString *)processSharedText:(NSString *)text {
    if (!text) return text;
    NSString *result = text;
    if (self.isCleanSharedLinksEnabled) {
        static NSRegularExpression *suffixRe;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            suffixRe = [self regex:@"\\.?\\s*(?:A s členstvom|A s členstvím|And with an?|Und mit einer?|AlzaPlus\\+ tagsággal).*$"
                           options:NSRegularExpressionCaseInsensitive];
        });
        result = [suffixRe stringByReplacingMatchesInString:result options:0 range:NSMakeRange(0, result.length) withTemplate:@""];
        result = [self.sentFromAppLabelRegex stringByReplacingMatchesInString:result options:0 range:NSMakeRange(0, result.length) withTemplate:@""];
        result = [result stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    if (self.isFxAlzaLinksEnabled) {
        result = [self rewriteUrlToFxAlzaIfEnabled:result];
    }
    return result;
}

+ (NSString *)processReferralPreviewText:(NSString *)text {
    if (text.length == 0) return text;
    NSString *result = text;
    if (self.isCleanSharedLinksEnabled) {
        result = [self.sentFromAppLabelRegex stringByReplacingMatchesInString:result options:0 range:NSMakeRange(0, result.length) withTemplate:@""];
    }
    return [self rewriteUrlToFxAlzaIfEnabled:result];
}

@end
