#!/usr/bin/env bash
# One-step install on the phone: build the tweak, inject it into the decrypted Alza IPA, sign it with the
# certificate in ./signing and install it over USB.
#
# Usage: scripts/deploy.sh [--no-build]
#
# Needs: Theos, cyan (pyzule-rw), zsign, pymobiledevice3 and usbmuxd (see README); the phone must trust this
# computer. signing/cert.p12 + signing/profile.mobileprovision: the certificate the phone already trusts (e.g.
# the one Feather uses). signing/password (optional) holds the .p12 password; default "<PASSWORD>".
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
PASSWORD="<PASSWORD>"
[ -f signing/password ] && PASSWORD="$(tr -d '\r\n' < signing/password)"
command -v pymobiledevice3 >/dev/null || { echo "pymobiledevice3 not found (uv tool install pymobiledevice3)" >&2; exit 1; }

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
pymobiledevice3 apps install "$ROOT/Alza-ellafyi.ipa"
echo "==> Done"
