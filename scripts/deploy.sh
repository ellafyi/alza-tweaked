#!/usr/bin/env bash
# One-step install on the phone: build the tweak, inject it into the decrypted Alza IPA, sign it with the
# certificate in ./signing and install it over USB or Wi-Fi (Apple Devices / iTunes Wi-Fi sync).
#
# Usage (from Windows): deploy.cmd [--no-build]
#        (from WSL):     scripts/deploy.sh [--no-build]
#
# Needs (WSL): Theos, cyan (pyzule-rw), zsign. Needs (Windows): pymobiledevice3 and the Apple Devices app
# (USB driver); the phone must trust this computer.
# signing/cert.p12 + signing/profile.mobileprovision: the certificate the phone already trusts (e.g. the one
# Feather uses). signing/password (optional) holds the .p12 password; default "flarestore".
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"
cd "$ROOT"

BUILD=1
for arg in "$@"; do
    case "$arg" in
        --no-build) BUILD=0 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

for f in Alza-Decrypted.ipa signing/cert.p12 signing/profile.mobileprovision; do
    [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }
done
PASSWORD="flarestore"
[ -f signing/password ] && PASSWORD="$(tr -d '\r\n' < signing/password)"
PMD3="$(command -v pymobiledevice3.exe || command -v pymobiledevice3 || true)"
[ -n "$PMD3" ] || { echo "pymobiledevice3 not found (Windows: uv tool install --python 3.12 pymobiledevice3)" >&2; exit 1; }

if [ "$BUILD" = 1 ]; then
    echo "==> Building"
    SCHEMES=rootless ./build.sh >/dev/null # the sideloaded IPA only needs the arm64 (rootless) dylib
fi
DEB="$(ls -t packages/*_iphoneos-arm64.deb | head -1)"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "==> Injecting $(basename "$DEB")"
cyan -i Alza-Decrypted.ipa -o "$WORK/injected.ipa" -f "$DEB" -u >/dev/null

echo "==> Signing"
zsign -q -k signing/cert.p12 -p "$PASSWORD" -m signing/profile.mobileprovision -z 1 -o "$ROOT/Alza-ellafyi.ipa" "$WORK/injected.ipa"

echo "==> Installing on the phone"
IPA="$ROOT/Alza-ellafyi.ipa"
case "$PMD3" in
    *.exe) IPA="$(wslpath -w "$IPA")" ;;
esac
"$PMD3" apps install "$IPA"
echo "==> Done"
