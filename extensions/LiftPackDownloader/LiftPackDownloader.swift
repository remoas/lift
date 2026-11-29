// Apple-Hosted, Managed Background Download extension.
// Do not embed this target or add BAUsesAppleHosting until App Store Connect
// hosting is approved (design/redesign-v2/apple-hosted-packs-setup.md).
//
// When that work is approved, add a Background Download target in Xcode
// (Application Extension → Background Download → Apple-Hosted, Managed),
// point it at this file, and share App Group group.com.benspink.lift with Lift.
// The system default implementation is enough (WWDC25 session 325); there is
// no custom shouldDownload(_:) filter.

import BackgroundAssets

@available(iOS 26, *)
@main
struct LiftPackDownloader {
    // Empty: the template's default managed downloader handles prefetch,
    // on-demand, and background updates from the pack manifests.
}
