#!/usr/bin/env bash
# Equipment picker, plate breakdown (two points and one), pin stack, the exercise
# settings row, and the Finish comparison with the last same-type day. Light and dark.
set -euo pipefail
APP="${1:?app}"
OUT="${2:-screenshots-review/equipment}"
BUNDLE=com.benspink.lift
mkdir -p "$OUT"
UDID=$(xcrun simctl create lift-equipment "iPhone 16")
trap 'xcrun simctl delete "$UDID" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"
xcrun simctl privacy "$UDID" grant notifications "$BUNDLE" 2>/dev/null || true
shoot() { # frame appearance [size]
  xcrun simctl ui "$UDID" appearance "$2"
  xcrun simctl ui "$UDID" content_size "${3:-large}"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" -LiftFixture "$1" >/dev/null
  sleep 3.5
  xcrun simctl io "$UDID" screenshot "$OUT/$1-$2${3:+-$3}.png" >/dev/null
}
for f in eq01-equipment-picker eq02-editor-plate-two eq03-editor-plate-one eq04-editor-pin-stack eq05-finish-legs eq06-finish-first-of-type eq07-exercise-settings; do
  shoot "$f" light
  shoot "$f" dark
done
# The plate breakdown at an accessibility size: both menus stack, the diagram stays.
shoot eq02-editor-plate-two light accessibility-extra-large
ls -la "$OUT"
