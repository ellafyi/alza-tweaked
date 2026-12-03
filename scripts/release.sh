#!/usr/bin/env bash
# Release artifacts into ./packages: the rootless + rootful .debs and an unsigned Alza IPA with the tweak
# injected, named Alza_<app version>_AlzaTweak_<tweak version>.ipa (sign it with your own certificate).
#
# Usage: scripts/release.sh
# Needs: Theos, cyan (pyzule-rw), python3 and the decrypted ./Alza-Decrypted.ipa.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"
cd "$ROOT"

[ -f Alza-Decrypted.ipa ] || { echo "missing Alza-Decrypted.ipa" >&2; exit 1; }
VERSION="$(sed -n 's/^Version: //p' control)"
APP_VERSION="$(python3 - <<'EOF'
import plistlib, re, zipfile
with zipfile.ZipFile("Alza-Decrypted.ipa") as z:
    name = next(n for n in z.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n))
    print(plistlib.loads(z.read(name))["CFBundleShortVersionString"])
EOF
)"

echo "==> Building $VERSION"
rm -f packages/*.deb packages/*.ipa
./build.sh >/dev/null

DEB="packages/com.ellafyi.alzatweak_${VERSION}_iphoneos-arm64.deb"
IPA="packages/Alza_${APP_VERSION}_AlzaTweak_${VERSION}.ipa"
echo "==> Injecting into Alza $APP_VERSION"
cyan -i Alza-Decrypted.ipa -o "$IPA" -f "$DEB" -u >/dev/null

ls -l packages
