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
  sleep 2.5
  xcrun simctl io "$UDID" screenshot "$OUT/$1-$2${3:+-ax3}.png" >/dev/null
}
for f in p01-log-plates p02-log-plates-empty p03-set-editor-plates p04-log-plates-large p05-log-plates-long-name \
         p06-exercise-plates p07-history-plates la-lock-ready-plates la-lock-resting-plates la-lock-ready-plates-empty \
         la-lock-ready-plates-large; do
  shoot "$f" light; shoot "$f" dark
done
for f in p01-log-plates p02-log-plates-empty p03-set-editor-plates p05-log-plates-long-name p06-exercise-plates la-lock-ready-plates; do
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
# Real Island, expanded: IslandCapture long-presses it; shoot while it holds.
( env TEST_RUNNER_LIFT_ISLAND=1 xcodebuild test-without-building -project Lift.xcodeproj -scheme Lift \
    -destination "id=$UDID" -derivedDataPath build/dd -only-testing:LiftUITests/IslandCapture/testExpandIsland >> "$LOG" 2>&1 \
    && echo "island test passed" >> "$LOG" || echo "island test FAILED" >> "$LOG" ) &
XB=$!
for _ in $(seq 1 240); do
  xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep -q "UIKitApplication:$BUNDLE" && break
  kill -0 "$XB" 2>/dev/null || break
  sleep 0.5
done
sleep 9
xcrun simctl io "$UDID" screenshot "$OUT/island-real-expanded-dark.png" >/dev/null || true
sleep 2
xcrun simctl io "$UDID" screenshot "$OUT/island-real-expanded-dark-2.png" >/dev/null || true
wait "$XB"
ls "$OUT" | wc -l
