# Alza Enhancements for iOS (CZ / SK)

iOS port of [mmenzyns/morphe-patches](https://github.com/mmenzyns/morphe-patches) (v1.9.2) for the official
**Alza** iOS app (`cz.juicymo.contracts.ios.Alza-01`). Ships as a `.deb` containing one dylib that can be
installed on a jailbroken device or injected into a sideloaded IPA.

The dylib links only system frameworks (no Cydia Substrate / ElleKit dependency) — hooks use the plain
Objective-C runtime, so injectors do not need to bundle a hooking library.

## Features

| Android patch | iOS port |
|---|---|
| **Hlídač shopů price history** — 365-day chart, real discount (EU Omnibus methodology), modes *Vypnuto / Velký / Kompaktní* | Same chart, discount methodology and three modes. Shown in a floating panel on the product screen (large chart collapses to a one-line bar, state remembered). Compact mode also removes the HomeCredit/installments block from the app's price data. Tap opens hlidacshopu.cz. |
| **Alza benefit prices** — Gold, Silver, ISIC, Bronze, B2B, Basic with promo toggles, grouping, copy offer / link | Same button card + dialog: grouped tier table, *Všechny ceníky mají stejnou cenu* box, AlzaPlus+/Cashback/Výkup chips, ISIC cashback correction, *Kopírovat nabídku*, *Kopírovat odkaz* / *FxAlza odkaz*. |
| **Smart link sharing** — fxalza.cz / sk.fxalza.cz product links, strip *„Odesláno z aplikace Alza…“* | Applied to everything the app shares (share sheet items) or copies (pasteboard) that mentions Alza. |
| Settings card in *Menu → Nastavení a zabezpečení* | Settings dialog, opened by **shaking the phone**, **long-pressing the product panel**, or **⚙︎** in the benefit prices dialog. |

The panel can be dragged vertically; its position is remembered. Czech or Slovak texts are chosen from the
detected market (API `country=`, price currency, locale).

## Install

Download/build the packages (`packages/`):

- `com.ellafyi.alzatweak_<ver>_iphoneos-arm64.deb` — rootless jailbreaks (Dopamine, palera1n rootless)
- `com.ellafyi.alzatweak_<ver>_iphoneos-arm.deb` — rootful jailbreaks

**Sideloading (no jailbreak):** inject either `.deb` into a *decrypted* Alza IPA with Sideloadly
(*Advanced options → Inject dylibs/frameworks*), Feather, ESign or [cyan](https://github.com/asdfzxcvbn/pyzule-rw)
(`cyan -i Alza.ipa -o Alza-patched.ipa -f com.ellafyi.alzatweak_*.deb`), then install the IPA. The dylib needs no
substrate, so leave "inject substrate/ElleKit" off unless your injector requires it.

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
| Compose `AndroidView` injection in the price section | `AZProductDock` added to the product screen's view |

`AZURLProtocol` is installed into every `NSURLSession` configuration (`+sessionWithConfiguration:…` hook) and
registered globally. It only intercepts `GET …/detailPriceInfo*` on Alza hosts; every other request is only
observed.

### Limitations

- Not verified on a device in this repository: the build, the core logic and the live APIs are tested
  (see above), the UI and the app integration are not. Product detection assumes the app calls the Alza web
  API for product details and pushes each screen as its own view controller (standard for SwiftUI
  `NavigationStack`); logs are written to the unified log with the `[AlzaTweak]` prefix
  (Console.app / `oslog`) to diagnose this.
- Shares created with `UIActivityItemsConfiguration` (SwiftUI `ShareLink`) are not rewritten; copying from such a
  share sheet still is (pasteboard hook).
- The panel floats over the product page instead of being laid out inside the SwiftUI price section.

## Credits & license

- Original patches, data model and UI design: [Mark Menzynski](https://github.com/mmenzyns) —
  [mmenzyns/morphe-patches](https://github.com/mmenzyns/morphe-patches).
- Price history data and methodology: [Hlídač shopů](https://www.hlidacshopu.cz/). Link previews: [fxalza.cz](https://fxalza.cz/).
- Licensed under the [GNU General Public License v3.0](LICENSE), including the additional terms in [NOTICE](NOTICE).
