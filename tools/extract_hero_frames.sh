#!/usr/bin/env bash
# Spec v2 §2.1: 4:3 hero frames at native resolution (960×720 from 1280×720 clips),
# from the frame the list thumbnail uses (1 s). Bundled, small, always available
# offline, so the hero never waits on a clip download (see clip-delivery-scope.md).
set -euo pipefail
cd "$(dirname "$0")/.."
out=App/Resources/ExerciseMedia/frames43
for v in App/Resources/ExerciseMedia/video/*.mp4; do
  stem=$(basename "$v" .mp4)
  ffmpeg -v error -y -ss 1 -i "$v" -frames:v 1 \
    -vf "crop=ih*4/3:ih,scale=-2:720:flags=lanczos" -q:v 5 "$out/$stem-hero.jpg"
done
ls "$out" | grep -c -- '-hero.jpg'
du -ch "$out"/*-hero.jpg | tail -1
