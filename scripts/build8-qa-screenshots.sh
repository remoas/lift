#!/usr/bin/env bash
# Build 8 QA: stack Plates frames (phone, Live Activity renders, light / dark,
# default and AX3) and the real Dynamic Island, compact and expanded.
# iPhone 16 Pro so the Island is present. Uses build/dd's UI-test bundle.
set -uo pipefail
APP="$1"; OUT="${2:-screenshots-review/build8-qa}"; LOG="${3:-review-logs/build8-qa.log}"
BUNDLE=com.benspink.lift
mkdir -p "$OUT" "$(dirname "$LOG")"
UDID=$(xcrun simctl create lift-b8 "iPhone 16 Pro")
trap 'xcrun simctl delete "$UDID" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"
xcrun simctl privacy "$UDID" grant notifications "$BUNDLE" 2>/dev/null || true
shoot() { # frame appearance [size]
  xcrun simctl ui "$UDID" appearance "$2"
  xcrun simctl ui "$UDID" content_size "${3:-large}"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" -LiftFixture "$1" >/dev/null
  sleep 3
  local f="$OUT/$1-$2${3:+-ax3}.png" other="$OUT/$1-light${3:+-ax3}.png"
  xcrun simctl io "$UDID" screenshot "$f" >/dev/null
  # CDO N1: a dark shot identical to its light one means the appearance hadn't
  # applied yet; relaunch and shoot again.
  if [ "$2" = dark ] && [ -f "$other" ] && cmp -s "$f" "$other"; then
    echo "reshoot $1 dark (matched light)" >> "$LOG"
    xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true; sleep 2
    xcrun simctl launch "$UDID" "$BUNDLE" -LiftFixture "$1" >/dev/null; sleep 4
    xcrun simctl io "$UDID" screenshot "$f" >/dev/null
  fi
}
for f in p01-log-plates p02-log-plates-empty p03-set-editor-plates p03b-set-editor-weight p04-log-plates-large p05-log-plates-long-name \
         p06-exercise-plates p07-history-plates la-lock-ready-plates la-lock-resting-plates la-lock-ready-plates-empty \
         la-lock-ready-plates-large; do
  shoot "$f" light; shoot "$f" dark
done
for f in p01-log-plates p02-log-plates-empty p03-set-editor-plates p03b-set-editor-weight p04-log-plates-large p05-log-plates-long-name p06-exercise-plates \
         p07-history-plates la-lock-ready-plates la-lock-ready-plates-large; do
  shoot "$f" light accessibility-extra-large; shoot "$f" dark accessibility-extra-large
done
xcrun simctl ui "$UDID" content_size large
for f in la-island-expanded-plates la-watch-ready-plates la-watch-resting-plates la-watch-plates-empty la-watch-plates-large \
         la-watch-plates-long-name la-watch-ready la-watch-rest-over la-watch-long-name la-watch-resting; do
  shoot "$f" dark
done
# Real Island, compact: the DEBUG demo Activity, Lift in the background.
xcrun simctl ui "$UDID" appearance dark
xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
xcrun simctl launch "$UDID" "$BUNDLE" -LiftLiveActivityDemo >/dev/null
sleep 4
xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null || true
sleep 3
xcrun simctl io "$UDID" screenshot "$OUT/island-real-compact-dark.png" >/dev/null || true
xcrun simctl terminate "$UDID" com.apple.Preferences >/dev/null 2>&1 || true
xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
# Real Island via XCUIScreen (IslandCapture): compact on Home, then long-pressed.
rm -rf build/island.xcresult build/island-att
env TEST_RUNNER_LIFT_ISLAND=1 xcodebuild test-without-building -project Lift.xcodeproj -scheme Lift \
  -destination "id=$UDID" -derivedDataPath build/dd -resultBundlePath build/island.xcresult \
  -only-testing:LiftUITests/IslandCapture/testExpandIsland >> "$LOG" 2>&1 \
  && echo "island test passed" >> "$LOG" || echo "island test FAILED" >> "$LOG"
mkdir -p build/island-att
xcrun xcresulttool export attachments --path build/island.xcresult --output-path build/island-att >> "$LOG" 2>&1 || echo "attachment export FAILED" >> "$LOG"
cat build/island-att/manifest.json >> "$LOG" 2>/dev/null || true
python3 - "$OUT" <<'PY' >> "$LOG" 2>&1
import json, shutil, sys, os
out = sys.argv[1]
m = json.load(open("build/island-att/manifest.json"))
for t in m:
    for a in t.get("attachments", []):
        name = a.get("suggestedHumanReadableName") or a["exportedFileName"]
        base = next((k for k in ("island-compact-home", "island-expanded-a", "island-expanded-b") if k in name), None)
        if base:
            dst = os.path.join(out, f"island-real-{base.replace('island-', '')}-dark.png")
            shutil.copy(os.path.join("build/island-att", a["exportedFileName"]), dst); print("copied", dst)
PY
ls "$OUT" | wc -l
