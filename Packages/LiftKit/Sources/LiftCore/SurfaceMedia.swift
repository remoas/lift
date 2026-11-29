import Foundation

/// Spec v2 AC 157–159: thumbnails on surfaces that can't read the app bundle
/// (the Live Activity extension, the Watch). Each ships square JPEGs made by
/// tools/make_surface_thumbs.py, named from the library mediaRef.
public enum SurfaceMedia {
    /// "video:bench-press" → "video-bench-press"; nil for a key that isn't licensed
    /// imagery (a generated clip with the Grok flag off) or isn't a media key.
    public static func thumbName(mediaRef: String?) -> String? {
        guard let mediaRef, let media = ExerciseMedia(key: mediaRef), media.isLicensedImagery else { return nil }
        return mediaRef.replacingOccurrences(of: ":", with: "-")
    }

    /// The Watch only has the library id of a live exercise.
    public static func thumbName(libraryID: String?, in library: ExerciseLibrary = .bundled) -> String? {
        guard let libraryID, let e = library.exercise(libraryID) else { return nil }
        return thumbName(mediaRef: e.mediaRef)
    }

    /// The no-media tile's SF Symbol, one per body region (shared with the app's Theme).
    public static func regionSymbol(_ region: String?) -> String {
        switch region {
        case "Chest": return "figure.strengthtraining.traditional"
        case "Shoulders": return "figure.arms.open"
        case "Back": return "figure.rower"
        case "Arms": return "dumbbell.fill"
        case "Legs": return "figure.step.training"
        case "Core": return "figure.core.training"
        case "Neck": return "figure.mind.and.body"
        default: return "figure.flexibility"
        }
    }

    public static func regionSymbol(libraryID: String?, in library: ExerciseLibrary = .bundled) -> String {
        regionSymbol(libraryID.flatMap { library.exercise($0) }?.primaryMuscles.first?.region)
    }
}
