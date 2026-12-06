#!/usr/bin/env bash
# Coach prototype frames, light and dark, on iPhone 16. DEBUG build only.
# co-00 uses the real availability gate (a simulator has no on-device model,
# so there is no Coach tab). co-01..04 use the mocked CoachExample responder
# and carry an on-screen "Example replies (mocked)" banner; co-03's reply is
# the real deterministic safety guard.
set -euo pipefail
APP="$1"; OUT="${2:-screenshots-review/coach}"
BUNDLE=com.benspink.lift
mkdir -p "$OUT"
UDID=$(xcrun simctl create lift-coach-shots "iPhone 16")
trap 'xcrun simctl delete "$UDID" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"
xcrun simctl privacy "$UDID" grant notifications "$BUNDLE" 2>/dev/null || true
shoot() { # frame appearance wait
  xcrun simctl ui "$UDID" appearance "$2"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" -LiftFixture "$1" >/dev/null
  sleep "${3:-3}"
  xcrun simctl io "$UDID" screenshot "$OUT/$1-$2.png" >/dev/null
}
for a in light dark; do
  shoot co-00-hidden "$a"
  shoot co-01-empty "$a"
  shoot co-02-example "$a" 6
  shoot co-03-referral "$a"
  shoot co-04-thinking "$a"
done
ls "$OUT"
