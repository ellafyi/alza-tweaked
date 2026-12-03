# Alza Enhancements for iOS (CZ / SK)

iOS port of [mmenzyns/morphe-patches](https://github.com/mmenzyns/morphe-patches) (v1.11.0) for the official
**Alza** iOS app (`cz.juicymo.contracts.ios.Alza-01`). Ships as a `.deb` containing one dylib that can be
installed on a jailbroken device or injected into a sideloaded IPA.

The dylib links only system frameworks (no Cydia Substrate / ElleKit dependency). Hooks use the plain
Objective-C runtime, so injectors do not need to bundle a hooking library.

## Features

| Feature | What it does |
|---|---|
| Price history (Hlídač shopů) | 365-day chart on the product page with the real discount or price increase. Large, compact (replaces the HomeCredit offer) or off. |
| Alza price tiers | Gold, Silver, ISIC, Bronze, B2B and Basic prices with promo toggles; copy the offer or the link. |
| Link sharing | Shared and copied product links use fxalza.cz and drop „Odesláno z aplikace Alza“. |
| AlzaPlus+ share dialog | Preview shows the fxalza link; the dialog can be turned back on after „Příště se neptat“. |
| Hide Alzee | Hides the floating AI assistant bubble. |
| Christmas splash | Skips the seasonal splash screen while Alza shows it. |
| Animation speed | Normal, 2×, 4× or off. |
| Settings | ⚙︎ in Menu → Nastavení a zabezpečení, shaking the phone, or long-pressing the product panel. |

## Install

Download/build the packages (`packages/`):

- `com.ellafyi.alzatweak_<ver>_iphoneos-arm64.deb`: rootless jailbreaks (Dopamine, palera1n rootless)
- `com.ellafyi.alzatweak_<ver>_iphoneos-arm.deb`: rootful jailbreaks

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
