#!/usr/bin/env bash
# One arm at a time: the Start side setting (equipment sheet), the logging prompt
# (Alternate: last time right, so today left), Off mode's "Side you started", and
# "L first" / "R first" in the exercise's history. Light and dark.
set -euo pipefail
APP="${1:?app}"
OUT="${2:-screenshots-review/start-side}"
BUNDLE=com.benspink.lift
mkdir -p "$OUT"
UDID=$(xcrun simctl create lift-start-side "iPhone 16")
trap 'xcrun simctl delete "$UDID" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"
shoot() { # frame appearance
  xcrun simctl ui "$UDID" appearance "$2"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" -LiftFixture "$1" >/dev/null
  sleep 3.5
  xcrun simctl io "$UDID" screenshot "$OUT/$1-$2.png" >/dev/null
}
for f in ss01-start-side-setting ss02-start-side-prompt ss03-start-side-off ss04-start-side-history; do
  shoot "$f" light
  shoot "$f" dark
done
ls -la "$OUT"
