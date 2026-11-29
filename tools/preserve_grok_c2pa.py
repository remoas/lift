#!/usr/bin/env python3
"""Copy accepted Grok Imagine raw MP4s into the app bundle, keeping C2PA.

ffmpeg remux/encode drops the C2PA box (verified with c2patool v0.29.0). The
raw GenerateVideo files already validate (claim signature + BMFF hash). This
ships those originals. Audio stays in the file; the app player composes a
video-only track and never touches the audio session (AC 50).
"""
import csv, os, re, shutil, subprocess, sys, json

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rawdir = os.environ.get("LIFT_MEDIA_RAW", "/workspace/lift/media-pilot/raw")
ship = os.path.join(root, "App/Resources/ExerciseMedia/video")
frames = os.path.join(root, "App/Resources/ExerciseMedia/frames43")
man_path = os.path.join(root, "tools/generated-exercise-media-manifest.csv")
att_path = os.path.join(os.environ.get("LIFT_MEDIA_PILOT", "/workspace/lift/media-pilot"), "logs/attempts.csv")

man = list(csv.DictReader(open(man_path)))
unique = [r for r in man if r["form_check"] != "reuse"]
atts = list(csv.DictReader(open(att_path))) if os.path.isfile(att_path) else []
last = {}
for a in atts:
    if a.get("kind") == "video" and a.get("result") in ("pass", "pass-pending-cdo-qa"):
        last[a["exercise"]] = a["attempt"]

def raw_for(fid, attempt):
    n = re.sub(r"^a", "", attempt or "1")
    for c in (f"{fid}.a{n}.raw.mp4", f"{fid}-a{n}.mp4", f"{fid}.raw.mp4", f"{fid}.a1.raw.mp4"):
        p = os.path.join(rawdir, c)
        if os.path.isfile(p):
            return p
    files = sorted(
        x for x in os.listdir(rawdir)
        if (x.startswith(fid + ".") or x.startswith(fid + "-"))
        and "xfade" not in x and "work" not in x and "cfr" not in x
    )
    return os.path.join(rawdir, files[-1]) if files else None

os.makedirs(frames, exist_ok=True)
report = []
for r in unique:
    fid = r["id"]
    src = raw_for(fid, last.get(fid, "1"))
    if not src:
        sys.exit(f"no raw for {fid}")
    dest = os.path.join(ship, f"{fid}.mp4")
    shutil.copy2(src, dest)
    thumb = os.path.join(frames, f"{fid}-thumb.jpg")
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-ss", "1", "-i", dest, "-frames:v", "1",
         "-vf", "crop=ih*4/3:ih,scale=208:156:flags=lanczos", "-q:v", "3", thumb],
        check=True,
    )
    report.append({"id": fid, "src": src, "bytes": os.path.getsize(dest)})

out_json = os.path.join(root, "tools/grok-c2pa-copy.json")
json.dump(report, open(out_json, "w"), indent=2)
print(f"copied {len(report)} unique Grok clips, {sum(x['bytes'] for x in report)/1e6:.1f} MB")
