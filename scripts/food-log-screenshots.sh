#!/usr/bin/env bash
# Food log frames (design/food-log/spec.md, ACs 124–138) in light and dark on an
# iPhone 16 with the newest iOS 26 runtime, plus the real voice gate on iOS 18
# (mic hidden) and iOS 26. DEBUG build only: in-memory fixtures behind
# -LiftFixture; every number comes from the bundled USDA table.
set -euo pipefail
APP="$1"; OUT="${2:-screenshots-review/food-log}"
BUNDLE=com.benspink.lift
# Named after CDO's Food tab frames F1–F11 (design/redesign-v2/renders/).
FRAMES=(fl-01-food fl-02-food-goal fl-03-food-no-mic fl-04-food-empty fl-05-listening fl-05b-estimating fl-06-preparing
  fl-07-follow-up fl-08-parsed fl-09-saved fl-10-edit fl-11-permission fl-12-type fl-13-no-match fl-14-settings
  fl-15-meal fl-16-log)
mkdir -p "$OUT"
runtime() { # major → newest matching runtime identifier
  xcrun simctl list runtimes -j | python3 -c "
import json,sys
rs=[r for r in json.load(sys.stdin)['runtimes'] if r.get('isAvailable') and r['platform']=='iOS' and r['version'].split('.')[0]=='$1']
rs.sort(key=lambda r: [int(x) for x in r['version'].split('.')])
print(rs[-1]['identifier'] if rs else '')"
}
boot() { # name runtime-id → UDID
  local udid
  udid=$(xcrun simctl create "$1" "iPhone 16" ${2:+"$2"})
  {
    xcrun simctl boot "$udid"
    xcrun simctl bootstatus "$udid" -b
    xcrun simctl spawn "$udid" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true || true
    xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
    xcrun simctl install "$udid" "$APP"
    xcrun simctl privacy "$udid" grant notifications "$BUNDLE" || true
  } >&2
  echo "$udid"
}
# Sample mid-canvas luminance without Pillow (the CI image has no PIL).
# Light and dark captures of fl-08-parsed previously came out as the same
# dark frame (QA re-check 90bc44f). sips is on every macOS runner.
appearance_of() { # png → light|dark
  local bmp
  bmp=$(mktemp "${TMPDIR:-/tmp}/lift-appXXXX.bmp")
  sips -s format bmp "$1" --out "$bmp" >/dev/null 2>&1 || { rm -f "$bmp"; return 1; }
  python3 -c "
import struct, sys
p=open(sys.argv[1],'rb').read()
off=struct.unpack_from('<I', p, 10)[0]
w,h=struct.unpack_from('<ii', p, 18)
row_bytes=((w*3+3)//4)*4
def pix(x,y):
    i=off+(h-1-y)*row_bytes+x*3
    b,g,r=p[i],p[i+1],p[i+2]
    return r+g+b
pts=[(w//2,h//3),(w//4,h//2),(3*w//4,h//2)]
avg=sum(pix(x,y) for x,y in pts)/len(pts)
print('light' if avg>400 else 'dark')
" "$bmp"
  local st=$?
  rm -f "$bmp"
  return $st
}
shoot() { # udid frame appearance file
  xcrun simctl ui "$1" appearance "$3"
  # Appearance needs a beat before launch; fl-13 dark was a light-mode duplicate (QA S4).
  sleep 1
  xcrun simctl terminate "$1" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$1" "$BUNDLE" -LiftFixture "$2" >/dev/null
  # Settings scrolls to Food; saved toast animates in.
  if [[ "$2" == fl-14-settings || "$2" == fl-09-saved ]]; then sleep 4; else sleep 3; fi
  xcrun simctl io "$1" screenshot "$OUT/$4.png" >/dev/null
  local got
  got=$(appearance_of "$OUT/$4.png" || true)
  if [[ -n "$got" && "$got" != "$3" ]]; then
    echo "retry $4: captured $got, wanted $3" | tee -a "$OUT/runtimes.txt" >&2
    xcrun simctl ui "$1" appearance "$3"
    sleep 2
    xcrun simctl terminate "$1" "$BUNDLE" >/dev/null 2>&1 || true
    xcrun simctl launch "$1" "$BUNDLE" -LiftFixture "$2" >/dev/null
    if [[ "$2" == fl-14-settings || "$2" == fl-09-saved ]]; then sleep 4; else sleep 3; fi
    xcrun simctl io "$1" screenshot "$OUT/$4.png" >/dev/null
    got=$(appearance_of "$OUT/$4.png" || true)
    echo "retry $4 now $got" | tee -a "$OUT/runtimes.txt" >&2
  fi
}
R26=$(runtime 26); R18=$(runtime 18)
echo "iOS 26 runtime: ${R26:-none}; iOS 18 runtime: ${R18:-none}" | tee "$OUT/runtimes.txt"
U26=$(boot lift-food-26 "$R26")
trap 'xcrun simctl delete "$U26" >/dev/null 2>&1 || true; [ -n "${U18:-}" ] && xcrun simctl delete "$U18" >/dev/null 2>&1 || true' EXIT
# All light, then all dark, so appearance does not flip mid-frame.
xcrun simctl ui "$U26" appearance light
sleep 2
for f in "${FRAMES[@]}"; do shoot "$U26" "$f" light "$f-light"; done
xcrun simctl ui "$U26" appearance dark
sleep 2
for f in "${FRAMES[@]}"; do shoot "$U26" "$f" dark "$f-dark"; done
# The real gate: whatever this simulator's SpeechTranscriber reports.
shoot "$U26" fl-00-real-gate light fl-00-real-gate-ios26-light
xcrun simctl delete "$U26" >/dev/null 2>&1 || true
if [ -n "$R18" ]; then
  U18=$(boot lift-food-18 "$R18")
  shoot "$U18" fl-00-real-gate light fl-00-real-gate-ios18-light
  shoot "$U18" fl-00-real-gate dark fl-00-real-gate-ios18-dark
fi
ls "$OUT" | tee "$OUT/index.txt" | wc -l
