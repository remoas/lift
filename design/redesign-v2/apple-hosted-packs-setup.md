# Apple-hosted clip packs — what still needs setting up

The app code for Managed Background Assets is in (`ManagedPackClips`, `ClipPacks`, the pack folders and manifests). **`MediaPolicy.appleHostedPacks` is off.** Nothing has been uploaded to App Store Connect, and the downloader extension is not embedded, because that work needs App Store Connect and is not approved yet.

## Already in the repo

- `packs/form-clips-core/` — 25 Grok originals, `prefetch` policy, `Manifest.json`
- `packs/form-clips-library/` — 106 Grok originals, `onDemand` policy, `Manifest.json`
- `App/Sources/Services/ManagedPackClips.swift` — `AssetPackManager` (iOS 26+), `url(for:)` so bytes stay identical
- `App/Sources/Services/LocalPackClips.swift` — DEBUG sideload / `-LiftPackRoot` (used until the flag is on)
- `extensions/LiftPackDownloader/LiftPackDownloader.swift` — stub for the Xcode template
- iOS 17–25: no Grok clips (scope option a). Heroes show the bundled 4:3 frame or poster; play is hidden.

## Steps that need App Store Connect or the Developer portal (not done)

1. **App Group.** In the Apple Developer account, create `group.com.benspink.lift`. Add it to the App ID for `com.benspink.lift` and to the new extension’s App ID. Then add the group to `App/Lift.entitlements` and the extension entitlements. (Adding the entitlement without registering the group will fail signing.)
2. **Downloader extension.** In Xcode: File → New → Target → Background Download, type **Apple-Hosted, Managed**, bundle ID e.g. `com.benspink.lift.packs`. Share the App Group with Lift. Replace the template with `extensions/LiftPackDownloader/LiftPackDownloader.swift`. Embed the extension in the Lift app target (`project.yml` `dependencies: - target: LiftPackDownloader embed: true`).
3. **Info.plist keys on the Lift app target only** (no other Background Assets keys):
   - `BAAppGroupID` = `group.com.benspink.lift`
   - `BAHasManagedAssetPacks` = `YES`
   - `BAUsesAppleHosting` = `YES`
4. **Package the packs** (on a Mac with Xcode 26):
   ```
   cd packs/form-clips-core && xcrun ba-package Manifest.json -o ../../build/packs/form-clips-core.aar
   cd ../form-clips-library && xcrun ba-package Manifest.json -o ../../build/packs/form-clips-library.aar
   ```
5. **Upload the `.aar` files to App Store Connect**, independent of the app build, with Transporter, `altool`, iTMSTransporter, or the App Store Connect API. Submit the packs for review with the TestFlight/App Store version. This is the App Store Connect step that is **not approved** yet.
6. **Turn the flag on:** `MediaPolicy.appleHostedPacks = true`.
7. **Verify on a TestFlight device** (required before any release):
   - Install, wait for the core pack, open Bench Press, play the clip.
   - Copy three files back off the device through `AssetPackManager` (one from core, one from library, one after a pack update).
   - Run `c2patool --detailed` and `shasum -a 256` on each; they must be `Valid` and byte-identical to the files in `packs/`.

## Local testing without App Store Connect

Apple’s “Testing asset packs locally” path (a local pack server + the packaged `.aar`, no ASC upload) can be used on a Mac once step 4’s `.aar` files exist. Until then, DEBUG builds sideload the folders with `scripts/sideload-clip-packs.sh` or `-LiftPackRoot`.
