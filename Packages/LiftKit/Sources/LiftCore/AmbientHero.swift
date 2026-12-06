import Foundation

/// Which clip the Log tab's empty state shows above "Add exercise" (squint fix L1,
/// design/squint-fixes: handoff AC 1 to 4). Bundled CC0 clips only: no network, and
/// no Grok clip, because a Grok clip would need its "Created with Grok" credit and
/// the hero is decorative with no controls to carry one.
public enum AmbientHero {
    /// Bundled CC0 clip used when nothing has been logged yet.
    public static let defaultStem = "incline-bench-press"

    /// The media of the most recently logged exercise that has a bundled CC0 clip
    /// (`recentMediaRefs` is newest first, nil for an exercise with no media),
    /// else the bundled default clip.
    public static func media(recentMediaRefs: [String?]) -> ExerciseMedia {
        for ref in recentMediaRefs {
            guard let ref, let media = ExerciseMedia(key: ref),
                  let stem = media.videoStem, LicensedMedia.videos.contains(stem) else { continue }
            return media
        }
        return .video("video/\(defaultStem).mp4")
    }

    /// Reduce Motion or Low Power Mode: the End poster only, never plays (AC 3).
    public static func playsClip(reduceMotion: Bool, lowPower: Bool) -> Bool {
        !reduceMotion && !lowPower
    }
}
