#!/usr/bin/env python3
"""Square thumbnails for the Live Activity (44 pt @3x) and Watch (30 pt @2x).

Phase 6/7 (spec AC 157-159): the widget and Watch extensions can't read the
app bundle, so each ships its own small set. One file per library mediaRef,
named `<kind>-<id>.jpg` (the ':' in the key becomes '-').
Sources: the bundled 4:3 frame thumb for clips, the start/hold still for CC0.
"""
import json, os, sys
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(ROOT, "App/Resources/ExerciseMedia")
LIB = os.path.join(ROOT, "Packages/LiftKit/Sources/LiftCore/Resources/exercise-library.json")
TARGETS = {os.path.join(ROOT, "Shared/SurfaceThumbs/Phone"): 132,
           os.path.join(ROOT, "Watch/Resources/Thumbs"): 64}

def source(ref):
    kind, ident = ref.split(":", 1)
    if kind == "video":
        for f in (f"frames43/{ident}-hero.jpg", f"frames43/{ident}-thumb.jpg", f"posters/{ident}-thumb.jpg"):
            p = os.path.join(MEDIA, f)
            if os.path.exists(p): return p
    elif kind == "still":
        return os.path.join(MEDIA, f"stills/{ident}-start.webp")
    elif kind == "hold":
        return os.path.join(MEDIA, f"stills/{ident}-hold.webp")
    return None

def square(im):
    w, h = im.size
    s = min(w, h)
    left = (w - s) // 2
    top = (h - s) // 2 if w >= h else int((h - s) * 0.35)  # portrait stills: keep the lifter's upper body
    return im.crop((left, top, left + s, top + s))

lib = json.load(open(LIB))
items = lib if isinstance(lib, list) else lib.get("exercises", [])
refs = sorted({e["mediaRef"] for e in items if e.get("mediaRef")})
for d in TARGETS: os.makedirs(d, exist_ok=True)
missing = 0
for ref in refs:
    src = source(ref)
    if not src or not os.path.exists(src):
        missing += 1; continue
    im = square(Image.open(src).convert("RGB"))
    name = ref.replace(":", "-") + ".jpg"
    for d, px in TARGETS.items():
        im.resize((px, px), Image.LANCZOS).save(os.path.join(d, name), quality=78, optimize=True)
print(f"{len(refs) - missing} thumbs, {missing} refs without a source")
