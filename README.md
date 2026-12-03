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
| AlzaPlus+ share dialog | Preview shows the fxalza link; the dialog can be switched off or back on („Příště se neptat“). |
| Hide Alzee | Hides the floating AI assistant bubble. |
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

Everything runs on Linux (WSL 2 included). Requires [Theos](https://theos.dev/docs/installation) with an iOS
SDK ≥ 15:

```sh
./build.sh            # rootless + rootful .deb into ./packages
make do               # build + install to a device configured via THEOS_DEVICE_IP
Tests/run.sh          # logic tests (GNUstep in Docker)
```

## Deploy to a sideloaded phone

`scripts/deploy.sh [--no-build]` builds the rootless package, injects it into `Alza-Decrypted.ipa` with cyan,
signs it with zsign using `signing/cert.p12` + `signing/profile.mobileprovision` (password in
`signing/password`, default `flarestore`) and installs it over USB. Needs:

```sh
sudo apt install usbmuxd                     # USB transport for the phone
uv tool install pymobiledevice3              # app install
uv tool install git+https://github.com/asdfzxcvbn/pyzule-rw   # cyan
# zsign: build from https://github.com/zhlynn/zsign and put it on PATH
```

Under WSL the iPhone has to be attached to the Linux VM first (USB/IP, e.g. `usbipd attach --wsl`); the phone
asks to trust the computer once.
