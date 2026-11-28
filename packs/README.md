# Grok form-clip packs

Untouched GenerateVideo originals, split for Background Assets:

| Pack | Policy | Files | Size (`du`) |
|---|---|---:|---:|
| `form-clips-core/` | `prefetch` | 25 | 49 MB |
| `form-clips-library/` | `onDemand` | 106 | 231 MB |

Each folder has a `Manifest.json` for `xcrun ba-package`. Do not remux or re-encode these MP4s (ffmpeg strips C2PA). See `design/redesign-v2/apple-hosted-packs-setup.md`.
