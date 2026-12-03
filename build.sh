#!/usr/bin/env bash
# Builds the rootless (iphoneos-arm64) and rootful (iphoneos-arm) .deb packages into ./packages.
# Builds from a temporary copy so it also works from Windows/WSL mounts, where dpkg-deb rejects 0777 permissions.
set -euo pipefail

: "${THEOS:=$HOME/theos}"
export THEOS

SRC="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

rsync -rlt --chmod=Du=rwx,Dgo=rx,Fu=rw,Fgo=r --exclude .theos --exclude packages "$SRC/" "$WORK/"
mkdir -p "$SRC/packages"

for scheme in ${SCHEMES:-rootless rootful}; do
    if [ "$scheme" = rootless ]; then pkg_scheme=rootless; else pkg_scheme=; fi
    make -C "$WORK" clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME="$pkg_scheme"
    cp "$WORK"/packages/*.deb "$SRC/packages/"
    rm -rf "$WORK/packages"
done

ls -l "$SRC/packages"
