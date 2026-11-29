#!/usr/bin/env bash
# Clip-viewer "Created with Grok" credit and Settings > Acknowledgements, light and dark.
set -euo pipefail
APP="$1"; OUT="${2:-screenshots-review/redesign-v2/credit}"
BUNDLE=com.benspink.lift
mkdir -p "$OUT"
UDID=$(xcrun simctl create lift-credit "iPhone 16")
trap 'xcrun simctl delete "$UDID" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT"/scripts/sideload-clip-packs.sh "$UDID" || true
xcrun simctl privacy "$UDID" grant notifications "$BUNDLE" 2>/dev/null || true
shoot() { # frame appearance wait
  xcrun simctl ui "$UDID" appearance "$2"
  xcrun simctl ui "$UDID" content_size large
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" -LiftFixture "$1" >/dev/null
  sleep "${3:-3}"
  xcrun simctl io "$UDID" screenshot "$OUT/$1-$2.png" >/dev/null
}
shoot 24h-clip-credit light 4
shoot 24h-clip-credit dark 4
shoot 11b-acknowledgements light 2.5
shoot 11b-acknowledgements dark 2.5
ls "$OUT" | wc -l
