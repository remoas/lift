# Grok clip C2PA check (28 Nov 2026)

Re-derived the shipped Grok Imagine MP4s from the raw GenerateVideo files in `/workspace/lift/media-pilot/raw`. ffmpeg remux (`-c copy`, with or without `+faststart`, with or without audio) drops the C2PA box entirely (`c2patool`: "No claim found"). The only path that keeps valid credentials is to ship the originals.

Verified with c2patool v0.29.0 on the copies in `App/Resources/ExerciseMedia/video`.

| | Count |
|---|---|
| Unique accepted Grok files (form_check=pass) | 131 |
| Library aliases that reuse those files | 35 |
| Exercises that show a Grok clip | 166 |
| Unique files with `validation_state: Valid` (signature + BMFF hash) | **131 / 131** |
| Of the 166 exercise mappings, files that kept credentials | **166 / 166** |
| CC0 workout-free-videos (unchanged, no C2PA) | 57 |

`signingCredential.untrusted` appears because the box does not have xAI's trust anchor; the claim signature and BMFF hash still validate.

## App size (ExerciseMedia/video)

| | Size |
|---|---|
| 131 Grok clips, previous ffmpeg re-encodes | 63.1 MB |
| 131 Grok clips, raw originals (C2PA kept) | 292.6 MB |
| 57 CC0 clips (unchanged) | 29.1 MB |
| Video folder before | 92.3 MB |
| Video folder after | 321.8 MB (308 MiB) |
| **Delta** | **+229.5 MB** |

The originals are already 1280×720, 24 fps, ~8 s, plus an AAC track and a JPEG poster. The app player builds a video-only composition and stays muted (AC 50), so the audio track is never played.
