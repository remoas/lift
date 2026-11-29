#!/usr/bin/env bash
# Redesign v2 review frames, light and dark, on iPhone 16 (Xcode's newest iOS,
# so iOS 26 glass), plus AX3 for the workout card and the set editor.
# DEBUG build only: frames come from the in-memory fixtures behind -LiftFixture.
# Usage: redesign-screenshots.sh <Lift.app> [out] [runtime-major]
set -euo pipefail
APP="$1"; OUT="${2:-screenshots-review/redesign-v2}"; MAJOR="${3:-}"
BUNDLE=com.benspink.lift
FRAMES=(01-log-empty 01b-log-active 01c-target-hit 03-workout 13-first-workout
  05-set-editor 05b-set-editor-bodyweight 05c-set-editor-add-weight 05d-set-editor-heavy
  06-pr-banner 07-finish 25-finish-sets-left 26-discard-toast 18b-picker-bench
  04-rest 04b-rest-full 04c-rest-food)
# A phase can pass its own list (ios.yml input redesign_frames); then no AX3 extras.
if [ -n "${REDESIGN_FRAMES:-}" ]; then read -r -a FRAMES <<< "$REDESIGN_FRAMES"; fi
mkdir -p "$OUT"
RT=""
if [ -n "$MAJOR" ]; then
  RT=$(xcrun simctl list runtimes -j | python3 -c "
import json,sys
rs=[r for r in json.load(sys.stdin)['runtimes'] if r.get('isAvailable') and r['platform']=='iOS' and r['version'].split('.')[0]=='$MAJOR']
rs.sort(key=lambda r: [int(x) for x in r['version'].split('.')])
print(rs[-1]['identifier'] if rs else '')")
  [ -n "$RT" ] || { echo "No iOS $MAJOR runtime"; exit 0; }
fi
# Phase 9 hardening: REDESIGN_DEVICE picks a smaller phone (first available of a
# comma-separated list), REDESIGN_CONTRAST=1 turns Increase Contrast on.
DEVICE="iPhone 16"
if [ -n "${REDESIGN_DEVICE:-}" ]; then
  IFS=',' read -r -a CANDIDATES <<< "$REDESIGN_DEVICE"
  for c in "${CANDIDATES[@]}"; do
    if xcrun simctl list devicetypes | grep -qF "$c ("; then DEVICE="$c"; break; fi
  done
fi
echo "Redesign device: $DEVICE"
UDID=$(xcrun simctl create lift-redesign "$DEVICE" $RT)
trap 'xcrun simctl delete "$UDID" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl spawn "$UDID" defaults write com.apple.Preferences DidShowContinuousPathIntroduction -bool true || true
xcrun simctl spawn "$UDID" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true || true
xcrun simctl spawn "$UDID" defaults write com.apple.Preferences KeyboardContinuousPathEnabled -bool false || true
if [ "${REDESIGN_CONTRAST:-}" = 1 ]; then xcrun simctl ui "$UDID" increase_contrast enabled || true; fi
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$UDID" "$APP"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT"/scripts/sideload-clip-packs.sh "$UDID" || true
xcrun simctl privacy "$UDID" grant notifications "$BUNDLE" 2>/dev/null || true
running() { local l; l=$(xcrun simctl spawn "$UDID" launchctl list 2>/dev/null || true); [[ "$l" == *"UIKitApplication:$BUNDLE"* ]]; }
shoot() { # frame appearance [size] [wait] [end]
  local end="${5:-}" args=(-LiftFixture "$1") name="$1"
  if [ -n "$end" ]; then args+=(-LiftScrollEnd); name="$1-end"; fi
  xcrun simctl ui "$UDID" appearance "$2"
  xcrun simctl ui "$UDID" content_size "${3:-large}"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" "${args[@]}" >/dev/null
  sleep "${4:-3}"
  # A frame shot from Springboard means the app died (QA: small History). Say so,
  # then relaunch once and wait longer.
  if ! running; then
    echo "NOT RUNNING after launch: $name $2 ${3:-}" | tee -a "$OUT/not-running.txt"
    xcrun simctl launch "$UDID" "$BUNDLE" "${args[@]}" >/dev/null || true
    sleep 7
  fi
  xcrun simctl io "$UDID" screenshot "$OUT/$name-$2${3:+-$3}.png" >/dev/null
}
# "frame@size" shoots that frame at a content size too (e.g. 03-workout@accessibility-extra-large);
# "frame+end" opens the scroll views at their end (-LiftScrollEnd), "frame+end@size" both.
for f in "${FRAMES[@]}"; do
  size=""; end=""
  [[ "$f" == *@* ]] && { size="${f#*@}"; f="${f%@*}"; }
  [[ "$f" == *+end ]] && { end=1; f="${f%+end}"; }
  wait=3; [ -n "$end" ] && wait=8
  shoot "$f" light "$size" "$wait" "$end"; shoot "$f" dark "$size" "$wait" "$end"
done
if [ -z "${REDESIGN_FRAMES:-}" ]; then
  shoot 03-workout light accessibility-extra-large
  shoot 03-workout dark accessibility-extra-large
  shoot 05-set-editor light accessibility-extra-large
fi
mkdir -p "$OUT/crash"; cp "$HOME"/Library/Logs/DiagnosticReports/Lift* "$OUT/crash/" 2>/dev/null || true
xcrun simctl list devices "$UDID" | grep -i iphone | head -1 > "$OUT/device.txt" || true
ls "$OUT" | wc -l
