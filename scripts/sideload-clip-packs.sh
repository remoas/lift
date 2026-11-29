#!/usr/bin/env bash
# Copy the Grok pack MP4s into a booted simulator's Application Support/ClipPacks
# so LocalPackClips can play them. Bytes are copied, never remuxed.
# Usage: sideload-clip-packs.sh <UDID>
set -euo pipefail
UDID="${1:?udid}"
BUNDLE=com.benspink.lift
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# The data container exists after install; create the folder if needed.
DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data 2>/dev/null || true)
if [ -z "${DATA:-}" ]; then
  # Launch once so iOS creates the container, then stop.
  xcrun simctl launch "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  sleep 2
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)
fi
DEST="$DATA/Library/Application Support/ClipPacks"
mkdir -p "$DEST"
cp -f "$ROOT"/packs/form-clips-core/*.mp4 "$ROOT"/packs/form-clips-library/*.mp4 "$DEST/"
echo "sideloaded $(ls "$DEST"/*.mp4 | wc -l) clips into $DEST"
