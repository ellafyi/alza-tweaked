# Alza Enhancements for iOS (CZ / SK)

iOS port of [mmenzyns/morphe-patches](https://github.com/mmenzyns/morphe-patches) (v1.11.0) for the official
**Alza** iOS app (`cz.juicymo.contracts.ios.Alza-01`). Ships as a `.deb` containing one dylib that can be
installed on a jailbroken device or injected into a sideloaded IPA.

The dylib links only system frameworks (no Cydia Substrate / ElleKit dependency) — hooks use the plain
Objective-C runtime, so injectors do not need to bundle a hooking library.

## Features

| Android patch | iOS port |
|---|---|
| **Hlídač shopů price history** — 365-day chart, real discount (EU Omnibus methodology), modes *Vypnuto / Velký / Kompaktní* | Same chart, discount methodology and three modes. The header always shows the real price change: real discount, *Zdraženo +X %* when Hlídač shopů reports a price increase, or *Bez slevy*. Shown in a floating panel on the product screen (large chart collapses to a one-line bar, state remembered). Compact mode also removes the HomeCredit/installments block from the app's price data. Tap opens hlidacshopu.cz. |
| **Alza benefit prices** — Gold, Silver, ISIC, Bronze, B2B, Basic with promo toggles, grouping, copy offer / link | Same button card + dialog: grouped tier table, *Všechny ceníky mají stejnou cenu* box, AlzaPlus+/Cashback/Výkup chips, ISIC cashback correction, *Kopírovat nabídku*, *Kopírovat odkaz* / *FxAlza odkaz*. |
| **Smart link sharing** — fxalza.cz / sk.fxalza.cz product links, strip *„Odesláno z aplikace Alza…“* | Applied to everything the app shares (share sheet items) or copies (pasteboard) that mentions Alza. The AlzaPlus+ referral dialog (*Sdílet i svůj kód?*) previews the fxalza link without the label, and *Nabízet sdílení kódu AlzaPlus+* turns the dialog back on after *Příště se neptat* (shown once Alza has stored that choice; applies after an app restart). |
| **Hide Alzee assistant** (off by default) | Overrides Alza's own bubble visibility preference (`button_visibility_key`) and its remote `isMagicButtonHideEnabled` flag. Hides immediately when Alza already allows hiding, otherwise after an app restart. |
| **Startup & animation tweaks** — skip the Christmas splash, animation speed *Normální / 2× / 4× / Vypnuto* | The splash setting filters Alza's remote `isChristmasModeEnabled` flag and is offered only while Alza's seasonal mode was on at the last start. Animation speed scales the app windows' Core Animation speed (UIKit transitions such as opening a product; animations SwiftUI drives itself are not affected). |
| Settings card in *Menu → Nastavení a zabezpečení* | A ⚙︎ button in the navigation bar of Alza's own *Menu → Nastavení a zabezpečení* screen opens the settings dialog; it also opens by **shaking the phone**, **long-pressing the product panel**, or **⚙︎** in the benefit prices dialog. *Kopírovat diagnostiku* at the bottom of the dialog copies a report about the screen underneath (views, scroll insets, recent log). |

The chart and the benefit prices button sit at the top of the product page content and scroll with it when the
page honours the space reserved for them; otherwise, or with *Panel v obsahu stránky* off, they float below
Alza's navigation bar (drag to move, position remembered). Czech or Slovak texts are chosen from the detected
market (API `country=`, price currency, locale).

## Install

Download/build the packages (`packages/`):

- `com.ellafyi.alzatweak_<ver>_iphoneos-arm64.deb` — rootless jailbreaks (Dopamine, palera1n rootless)
- `com.ellafyi.alzatweak_<ver>_iphoneos-arm.deb` — rootful jailbreaks

**Sideloading (no jailbreak):** inject either `.deb` into a *decrypted* Alza IPA with Sideloadly
(*Advanced options → Inject dylibs/frameworks*), Feather, ESign or [cyan](https://github.com/asdfzxcvbn/pyzule-rw)
(`cyan -i Alza.ipa -o Alza-patched.ipa -f com.ellafyi.alzatweak_*.deb`), then install the IPA. The dylib needs no
substrate, so leave "inject substrate/ElleKit" off unless your injector requires it.

**One step from this computer:** `deploy.cmd` (Windows) or `scripts/deploy.sh` (WSL) builds the tweak, injects
it into `Alza-Decrypted.ipa`, signs it with `signing/cert.p12` + `signing/profile.mobileprovision` (zsign) and
installs it on the iPhone with pymobiledevice3, over USB or Wi-Fi sync. Use the certificate the phone already
trusts, e.g. the one in Feather (`pymobiledevice3 apps pull --documents thewonderofyou.Feather Documents/Certificates .`);
`signing/password` holds the `.p12` password if it is not `flarestore`. `--no-build` reuses the last package.
Setup: Apple Devices app (USB driver) and `uv tool install --python 3.12 pymobiledevice3` on Windows; Theos,
[cyan](https://github.com/asdfzxcvbn/pyzule-rw) and [zsign](https://github.com/zhlynn/zsign) in WSL.

## Build

Requires [Theos](https://theos.dev/docs/installation) (macOS, Linux or WSL) with an iOS SDK ≥ 15:

```sh
./build.sh            # rootless + rootful .deb into ./packages
make do               # build + install to a device configured via THEOS_DEVICE_IP
```

`build.sh` builds from a temporary copy so it also works from a Windows drive under WSL.

## Tests

`Tests/run.sh` compiles the Foundation-only core (link rewriting, discount methodology, tier math,
API parsing, traffic detection, HomeCredit stripping) against GNUstep in Docker and runs it against recorded
API responses in `Tests/Fixtures`. `Tests/run.sh --live` also calls the real Hlídač shopů and Alza APIs through
the tweak's clients.

## How it maps onto the iOS app

The Android patches hook obfuscated Compose/Fragment internals. The iOS app shares its Kotlin core (KMP, Ktor)
but renders with SwiftUI, so the port hooks stable system APIs instead:

| Android hook | iOS hook |
|---|---|
| `ShareCommand.Companion.share` | `-[UIActivityViewController initWithActivityItems:applicationActivities:]` (strings, URLs, item sources) and `UIPasteboard` writers |
| `ProductDetailParams` / `GodFragment.onCreateView` (which product is open) | `AZURLProtocol` sees the app's `webapi.alza.cz/api/commodity/v1/<id>/detailPriceInfo*` request (plus other product-scoped URLs); `-[UIViewController viewDidAppear:]` binds the id to the screen that appeared |
| `ProductPrices.getAlternativePrice()` (compact mode) | `AZURLProtocol` nulls `alternativePriceTag` in the `detailPriceInfo` response; the same response provides the price box (discount header, currency) |
| Remote `isChristmasModeEnabled` / `isMagicButtonHideEnabled` flags | `-[AppCommon.FirebaseRemoteConfigSdkTools getBooleanKey:]` (Swift bridge the Kotlin core reads Firebase Remote Config through) |
| SharedPreferences `button_visibility_key` (Alzee) | `-[NSUserDefaults objectForKey:]` / `boolForKey:` for that key (Kotlin multiplatform-settings on `NSUserDefaults`) |
| Compose `MotionDurationScale` | `UIWindow.layer.speed` of the app's windows |
| `ProductDetailReferralShareParams.getShareUrl` + preview label | `-[SharedProductDetailReferralShareViewState shareUrl / previewReferralMessage]`, hooked once Kotlin/Native has attached the exported methods |
| Referral settings store (`productDetailReferralShare`) | Alza's stored choice in `NSUserDefaults` (standard and suites the app creates) |
| Compose `AndroidView` injection in the price section | `AZScrollSlot`: extra top `additionalSafeAreaInsets` on the page's `NavigationStackHostingController` (SwiftUI insets its `ScrollView` by the safe area and resets UIKit content insets) with the view placed in that space inside the scroll view |
| Menu settings card | `UIBarButtonItem` added to the Settings & Security screen's `navigationItem`, found via `-[SharedMviViewModel sendIntentIntent:completionHandler:]` receiving `SharedSettingsAndSecuritySettingsIntent…` or the screen title |

`AZURLProtocol` is installed into every `NSURLSession` configuration (`+sessionWithConfiguration:…` hook) and
registered globally. It only intercepts `GET …/detailPriceInfo*` on Alza hosts; every other request is only
observed.

### Limitations

- Not verified on a device in this repository: the build, the core logic and the live APIs are tested
  (see above), the UI and the app integration are not. Product detection assumes the app calls the Alza web
  API for product details and pushes each screen as its own view controller (standard for SwiftUI
  `NavigationStack`); logs are written to the unified log with the `[AlzaTweak]` prefix
  (Console.app / `oslog`) to diagnose this. The Alzee, splash, animation and referral hooks were located by
  static analysis of Alza 2026.24.0 (symbols and Kotlin string literals), not by running them.
- Shares created with `UIActivityItemsConfiguration` (SwiftUI `ShareLink`) are not rewritten; copying from such a
  share sheet still is (pasteboard hook).
- The panel sits above the product page content (images included), not inside the SwiftUI price section:
  SwiftUI content cannot be split from the outside. If the screen drops the reserved space three times the
  panel goes back to floating.

## Credits & license

- Original patches, data model and UI design: [Mark Menzynski](https://github.com/mmenzyns) —
  [mmenzyns/morphe-patches](https://github.com/mmenzyns/morphe-patches).
- Price history data and methodology: [Hlídač shopů](https://www.hlidacshopu.cz/). Link previews: [fxalza.cz](https://fxalza.cz/).
- Licensed under the [GNU General Public License v3.0](LICENSE), including the additional terms in [NOTICE](NOTICE).
