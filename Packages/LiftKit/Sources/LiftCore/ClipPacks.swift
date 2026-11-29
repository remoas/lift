import Foundation

/// The two Grok-clip packs described in design/redesign-v2/clip-delivery-scope.md.
/// CC0 clips stay in the app bundle; Grok originals live only in these packs.
public enum ClipPacks {
    public static let coreID = "form-clips-core"
    public static let libraryID = "form-clips-library"

    /// 25 Grok stems that cover the top-50 exercises (the other top-50 clips are CC0 or stills).
    public static let core: Set<String> = [
        "arnold-press",
        "bench-press",
        "bulgarian-split-squat",
        "cable-crossover",
        "chin-up",
        "deadlift",
        "dumbbell-lunge",
        "dumbbell-shoulder-press",
        "face-pull",
        "front-squat",
        "goblet-squat",
        "hammer-curls-2",
        "hanging-leg-raise",
        "incline-dumbbell-press",
        "leg-extension",
        "one-arm-dumbbell-row",
        "overhead-triceps-extension",
        "pec-deck",
        "preacher-curl",
        "pullups",
        "seated-dumbbell-press",
        "shoulder-press-machine",
        "t-bar-row",
        "trap-bar-deadlift",
        "triceps-pushdown"
    ]

    public static var library: Set<String> { LicensedMedia.grok.subtracting(core) }

    /// Pack that holds this Grok stem, or nil if it is not a Grok clip.
    public static func packID(for stem: String) -> String? {
        if core.contains(stem) { return coreID }
        if LicensedMedia.grok.contains(stem) { return libraryID }
        return nil
    }

    /// Path inside the pack (and the merged Apple-hosted namespace).
    public static func relativePath(for stem: String) -> String { "\(stem).mp4" }
}


extension MediaPolicy {
    /// On in Release (TestFlight internal) now that the packs are hosted in App Store
    /// Connect; off in DEBUG, which sideloads them (`LocalPackClips`) so CI screenshots
    /// and tests are unchanged. When on, iOS 26 uses `ManagedPackClips` / `AssetPackManager`.
    /// See design/redesign-v2/apple-hosted-packs-setup.md.
    public static var appleHostedPacks: Bool = {
        #if DEBUG
        return false
        #else
        return true
        #endif
    }()
}
