#!/usr/bin/env bash
# Clip viewer and exercise-detail hero, light and dark.
# Bench press is a Grok clip; barbell squat is a bundled CC0 clip.
# cv-unavailable is the quiet line after a tap when the clip cannot load.
set -euo pipefail
APP="${1:?app}"
OUT="${2:-screenshots-review/clip-framing}"
BUNDLE=com.benspink.lift
mkdir -p "$OUT"
UDID=$(xcrun simctl create lift-clip-framing "iPhone 16")
trap 'xcrun simctl delete "$UDID" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Grok bytes stay out of the app bundle. Sideload so the bench viewer can play.
"$ROOT"/scripts/sideload-clip-packs.sh "$UDID" || true
xcrun simctl privacy "$UDID" grant notifications "$BUNDLE" 2>/dev/null || true
shoot() { # frame appearance seconds
  xcrun simctl ui "$UDID" appearance "$2"
  xcrun simctl ui "$UDID" content_size large
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" -LiftFixture "$1" >/dev/null
  sleep "$3"
  xcrun simctl io "$UDID" screenshot "$OUT/$1-$2.png"
}
# Heroes: the poster is bundled.
shoot 24a-media-video light 3
shoot 24a-media-video dark 3
shoot cv-hero-squat light 3
shoot cv-hero-squat dark 3
# Viewers open at 0.8s. Wait for a decoded frame, not a black layer.
shoot 24h-clip-credit light 4.5
shoot 24h-clip-credit dark 4.5
shoot cv-viewer-squat light 4.5
shoot cv-viewer-squat dark 4.5
shoot cv-unavailable light 3
shoot cv-unavailable dark 3
ls -la "$OUT"
