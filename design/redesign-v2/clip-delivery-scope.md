# Lift · Delivering the Grok form clips after install

Written by the iOS Developer, 28 Nov 2026 (about 5pm AST, Bermuda, UTC-4). Updated the same evening after Ben approved the plan.

**Status, 28 Nov 2026, evening AST.** The code path is in. Grok originals live in `packs/` (not the app bundle). `MediaPolicy.appleHostedPacks` is **off** until App Store Connect hosting is approved; DEBUG sideloads packs for screenshots. iOS 17–25 uses option (a): no Grok clips, bundled frame or poster only. Bundled ExerciseMedia is **76 MB** (`du`): 28 MB CC0 video, 14 MB posters, 14 MB 4:3 frames, 22 MB stills. Setup that still needs ASC is in `apple-hosted-packs-setup.md`.

## The problem in one paragraph

- C2PA survives only if the bytes are untouched. Shipping the GenerateVideo originals keeps all 166 exercise mappings (131 unique files) `Valid` under c2patool. Every ffmpeg remux or re-encode strips the credentials (see `tools/grok-c2pa-report.md`).
- The cost is size. The bundled `video/` folder went from 92.3 MB to 321.8 MB: 292.6 MB of Grok originals plus 29.1 MB of CC0 clips.
- The fix: keep the bytes untouched, but deliver them after install instead of inside the app.

## What's already in the code (redesign-v2, phase 5)

All clip loading goes through one seam, `MediaStore` (`App/Sources/Services/MediaStore.swift`):

- **`MediaStore.clips: any ClipSource`** is one line. Today it's `BundledClips()`.
- **`ClipSource.state(forClip:)`** returns `.ready(URL)`, `.downloading` or `.unavailable`. `prefetch(_:)` asks for clips ahead of use.
- **Views never touch clip paths.**
  - The hero, clip viewer and thumbnails call `MediaStore.hero(for:)`, `MediaStore.clip(for:)`, `MediaStore.player(for:)` and `MediaStore.thumbnail(for:side:)`.
  - The hero already shows a quiet **"Downloading form clips"** capsule for `.downloading`. It hides the play button for `.unavailable`.
- **Frames and stills stay bundled.** The 4:3 hero frames (12 MB), thumbs (2.2 MB) and CC0 stills (22 MB) are small and stay in the app. Lists, thumbnails and heroes therefore work offline and on first open. Only the clip viewer waits on a download.

Moving clips out of the bundle means writing one new `ClipSource` (plus the extension and packaging below). It does not need a view rewrite.

## Options

| | **Managed Background Assets, Apple-hosted** | **Managed Background Assets, own CDN** | **Background Assets, unmanaged (`BADownloaderExtension`)** | **On-Demand Resources** |
|---|---|---|---|---|
| OS (Lift's minimum is iOS 17) | **iOS 26+ only** | iOS 26+ only | iOS 16.1+ (essential downloads 16.4+), so all of Lift's range | iOS 9+ |
| Status | Current (WWDC25), Apple's stated successor to ODR | Current | Current (older API, still supported) | **Deprecated** as of iOS 27; App Store Connect stops accepting ODR from apps that never used it from early 2027 |
| Hosting | Apple, included in the Developer Program. 200 GB of compressed assets and 200 asset packs per app record | Ours (e.g. Cloudflare R2), so we pay egress and run the server | Ours (CDN) | Apple (App Store) |
| Updates | Pack versions uploaded to ASC separately from builds | Ours | Ours | Only with an app update |
| Download policies | `essential` (part of install), `prefetch` (starts at install, continues after), `onDemand` | Same | Essential (at install, size declared in Info.plist) and non-essential, scheduled by our extension code | Install / prefetch / on-demand tags |
| Bytes identical, so C2PA survives? | Expected yes: packs are compressed for transport (lossless) and handed back as files. **Must verify** by running c2patool on a file read back from a TestFlight install | Same, plus we control the files | Yes, we write exactly what we download | Yes, lossless, but deprecated |
| New pieces | Background Download extension (Apple-Hosted Managed template), App Group on app and extension, `BAHasManagedAssetPacks` / `BAUsesAppleHosting` Info keys, `ba-package` manifests, upload with Transporter / altool / ASC API | Same, minus Apple hosting, plus a server | Extension with our own scheduling code, App Group, Info keys, a CDN, a manifest and a checksum list | Tags in Xcode only |

Notes:
- **App Store limits that matter here.** The app bundle limit (4 GB uncompressed) isn't close. The issue is install size, which affects conversion and storage, not a hard cap.
- **What the product page shows.** It shows an "Up to" size that **includes essential packs**. A `prefetch` or `onDemand` pack does not count towards it.
- **watchOS.** Managed and Apple-hosted assets don't cover watchOS. The Watch app ships no clips anyway: phase 7 adds 30 pt still thumbnails only.

## Recommendation

1. **iOS 26 and later.**
   - Use Managed Background Assets with **Apple hosting**.
   - Make one **`form-clips-core`** pack with the **`prefetch`** policy. It holds the 25 Grok clips that cover the top-50 exercises by popularity (40 of the top 50 have a clip; the other 15 of those are CC0), about **51 MB**. It starts downloading during install and finishes in the background, so the lifts people open first are ready almost at once.
   - Make one **`form-clips-library`** pack with the **`onDemand`** policy. It holds the other 106 Grok clips, about **242 MB**. Request it once when the first exercise detail opens, after the core pack has finished.
   - Two packs keeps manifests and ASC simple: well under 200 packs, no per-clip pack churn.
2. **iOS 17–25.** Pick one of these (Ben's call):
   - **(a) Simplest.** No clips on these versions. The hero shows its bundled 4:3 frame with no play button (`.unavailable`), and thumbnails are unchanged. The clip viewer is iOS 26+. No server.
   - **(b) Full parity.** An unmanaged `BADownloaderExtension` (or plain `URLSession` from the app) fetching the same untouched MP4s from our CDN, keyed by stem, with a SHA-256 list bundled in the app.
   - My pick is (a) for the first release. Lift is built with Xcode 26, and iOS 26 adoption will carry most users. (b) can follow if Ben wants parity.
3. **The 57 CC0 clips (29.1 MB) stay bundled.** They carry no C2PA, they're small, and keeping them means some clips always play offline. Moving them into the core pack saves another 29 MB if Ben wants the smallest install.
4. **Retire `posters/` (14 MB).** Nothing in redesign-v2 reads them any more. MediaStore uses `frames43/` for thumbs and heroes. That saving is independent of this plan.

## Behaviour

- **First open (iOS 26).**
  - Lists, thumbnails and heroes are complete from the bundle.
  - The core pack is usually done by first launch. If not, a core exercise's hero shows its frame and "Downloading form clips" until `ensureLocalAvailability` returns. The play button then appears with no layout jump.
  - The library pack is requested when the first exercise detail opens, never at launch, so it doesn't compete with the first workout.
- **Prefetched first:**
  - the core pack (top-50 exercises);
  - then, for exercises in today's workout and the Log "recents", `MediaStore.prefetch` asks for the library pack early if it isn't local yet. It's one pack, so that is one request.
- **Offline or not yet downloaded.**
  - The hero keeps the bundled 4:3 frame (or the CC0 stills).
  - With no media at all, the exercise keeps its symbol tile or compact header (AC 153).
  - The quiet "Downloading form clips" capsule shows while a request is in flight. Otherwise the play button is simply absent (`.unavailable`).
  - There is never a spinner over the photo, an error alert, or an empty hero.
- **Storage and purge.**
  - Downloaded packs live in the app's managed storage, not the bundle.
  - The system can reclaim `onDemand` packs under storage pressure. `MediaStore` then reports `.downloading` / `.unavailable` and re-requests on the next detail open.
  - Lift never deletes the core pack itself. It removes the library pack (`AssetPackManager.remove`) only if a Settings › Storage row is added later; I'm not proposing one now.
  - Pack updates (e.g. a re-generated clip) arrive with no app update, and the system swaps the files.
- **Credit.** "Created with Grok" stays in the clip viewer and Acknowledgements unchanged. Since the viewer only shows a delivered original, every clip with the credit also carries intact C2PA.
- **Verification before any release.**
  - In a TestFlight build, read three files back through `AssetPackManager` (core, library, and one updated pack version). Copy them off the device and run `c2patool --detailed` on each. They must be `Valid` and byte-identical (SHA-256) to `tools/` sources.
  - Add a debug-only check that hashes a delivered clip against the bundled checksum list.

## Install size

Megabytes from the repo. The app's code and other resources add a few MB on top of the media; the App Store thinning report will give the real figure.

| | Clip media in the install | ExerciseMedia total | Notes |
|---|---:|---:|---|
| Before the C2PA change (encoded clips) | 92 MB | ~130 MB | C2PA stripped |
| **Now (redesign-v2, originals bundled)** | **322 MB** | **~375 MB** | 131 Grok originals + 57 CC0, plus 12 MB of new hero frames |
| Recommended (Grok clips in packs, CC0 bundled, posters retired) | 29 MB | **~66 MB** | +~51 MB core pack downloading in the background at install, +~242 MB library pack on demand |
| Smallest (CC0 clips also in the core pack) | 0 MB | **~37 MB** | Frames, thumbs and stills only |

On iOS 26 the product page "Up to" size would show the bundle only, because neither pack is `essential`.

## Effort

| Work | Days |
|---|---:|
| Background Download extension (Apple-Hosted Managed template), App Group, Info keys, XcodeGen targets | 1.0 |
| `ba-package` manifests and a script for the two packs; local testing per Apple’s “Testing asset packs locally” | 1.0 |
| `ManagedPackClips: ClipSource` (`AssetPackManager` status, `ensureLocalAvailability`, progress into `.downloading`), first-open and prefetch rules | 1.0 |
| Byte-identity and C2PA verification on a TestFlight build, purge / offline / airplane-mode QA, VoiceOver of the quiet state | 1.0 |
| ASC upload and TestFlight pack testing (needs Ben's yes; touches App Store Connect) | 0.5 |
| **Subtotal, iOS 26 (option a for 17–25)** | **4.5** |
| Option (b): CDN bucket, checksum manifest, `URLSession` / `BADownloaderExtension` path for iOS 17–25, retries and resume | +2.5 |
| **Total with iOS 17–25 parity** | **7.0** |

## Not verified

- I haven't built a pack, run `ba-package`, or confirmed on device that the files `AssetPackManager` hands back are byte-identical. The C2PA claim above is an expectation to test, not a result.
- I haven't checked Apple's current purge rules for `prefetch` packs beyond the documentation summary. The fallback states cover a purge either way.
- The size figures come from the repo's media folders, not an App Store Connect thinning report (nothing was uploaded).

Sources:
- Apple, "Overview of Apple-hosted asset packs" and "Apple-hosted asset pack size limits" (App Store Connect Help).
- "Creating managed asset packs" and "Downloading Apple-hosted asset packs" (Background Assets documentation).
- WWDC25 session 325, "Discover Apple-Hosted Background Assets".
- "On-Demand Resources size limits" (App Store Connect Help; deprecation notice).
