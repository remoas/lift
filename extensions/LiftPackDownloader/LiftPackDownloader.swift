// Apple-Hosted, Managed Background Download extension (Xcode's "Background Download ->
// Apple-Hosted, Managed" template). The system's default implementation handles prefetch,
// on-demand and background updates from the pack manifests; no custom filter.
// See design/redesign-v2/apple-hosted-packs-setup.md.

import BackgroundAssets
import ExtensionFoundation
import StoreKit

@available(iOS 26, *)
@main
struct LiftPackDownloader: StoreDownloaderExtension {
    func shouldDownload(_ assetPack: AssetPack) -> Bool { true }
}
