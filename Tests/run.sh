#!/usr/bin/env bash
# Builds and runs the Foundation-only logic tests with GNUstep (clang + libobjc2) in Docker.
# Usage: Tests/run.sh [--live]   (--live additionally calls the real Hlídač shopů / Alza APIs)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
docker build -q -t az-gnustep -f "$ROOT/Tests/gnustep.Dockerfile" "$ROOT/Tests" >/dev/null

docker run --rm -v "$ROOT":/src:ro -w /src az-gnustep bash -c '
    . /usr/GNUstep/System/Library/Makefiles/GNUstep.sh
    set -euo pipefail
    mkdir -p /tmp/t && cp -r Tests/Fixtures /tmp/t/
    clang -fobjc-arc -fblocks -Wall -Wno-unused-function $(gnustep-config --objc-flags) -ISources \
        Sources/AZCore.m Sources/AZPriceHistoryData.m Sources/AZBenefitPriceData.m Sources/AZNetwork.m \
        Sources/AZURLProtocol.m Sources/AZPriceRowScan.m Tests/LogicTests.m \
        -o /tmp/t/LogicTests $(gnustep-config --base-libs) -ldispatch
    /tmp/t/LogicTests "$@"
' _ "$@"
