import SwiftUI
import AVFoundation
import LiftCore

/// Where clip bytes come from. Today every clip is in the app bundle; a later
/// source (Background Assets asset packs, or a download) only has to implement
/// this, and no view changes (design/redesign-v2/clip-delivery-scope.md).
protocol ClipSource: Sendable {
    /// The clip's state right now. Must hand back the original file untouched
    /// (byte-identical), so its C2PA credentials stay valid.
    func state(forClip stem: String) async -> MediaStore.ClipState
    /// Ask for a clip ahead of use (e.g. on detail appear). No-op when bundled.
    func prefetch(_ stems: [String]) async
}

/// Clips shipped inside the app (the 322 MB C2PA originals; Ben is weighing the
/// size, 28 Nov 2026).
struct BundledClips: ClipSource {
    func state(forClip stem: String) async -> MediaStore.ClipState {
        MediaStore.url("video/\(stem).mp4").map { .ready($0) } ?? .unavailable
    }
    func prefetch(_ stems: [String]) async {}
}

/// The one door to exercise media. Views never build a media path or touch the
/// bundle themselves.
/// - Stills, 4:3 frames (thumbs and heroes) and posters are small and always
///   bundled, so lists and heroes work offline and on first open.
/// - Clips go only through `clip(for:)` / `player(for:)`, backed by `clips`.
enum MediaStore {
    enum ClipState: Equatable, Sendable {
        case ready(URL)
        /// Being fetched: the hero shows its frame and a quiet "Downloading form clips".
        case downloading
        /// Not available (offline and not cached, or no such clip): frame only, no play.
        case unavailable
    }

    /// Swap this one line to move clips out of the bundle.
    static let clips: any ClipSource = BundledClips()

    private static let cache = NSCache<NSString, UIImage>()

    /// Bundled file under ExerciseMedia/. Internal to media loading; never for clips
    /// outside `BundledClips`.
    static func url(_ relative: String) -> URL? {
        Bundle.main.url(forResource: "ExerciseMedia/" + relative, withExtension: nil)
    }

    // MARK: Clips

    static func clip(for media: ExerciseMedia) async -> ClipState {
        guard let stem = media.videoStem else { return .unavailable }
        return await clips.state(forClip: stem)
    }

    static func prefetch(_ media: [ExerciseMedia]) async {
        await clips.prefetch(media.compactMap(\.videoStem))
    }

    /// A muted, looping, video-only player: the audio track is dropped, so the
    /// shared audio session is never touched (AC 50). nil when the clip isn't ready.
    @MainActor
    static func player(for media: ExerciseMedia) async -> (player: AVQueuePlayer, looper: AVPlayerLooper, duration: Double)? {
        guard case .ready(let url) = await clip(for: media) else { return nil }
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let dur = try? await asset.load(.duration) else { return nil }
        let comp = AVMutableComposition()
        guard let v = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              (try? v.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: track, at: .zero)) != nil else { return nil }
        v.preferredTransform = (try? await track.load(.preferredTransform)) ?? .identity
        let q = AVQueuePlayer()
        q.isMuted = true
        q.preventsDisplaySleepDuringVideoPlayback = false
        q.audiovisualBackgroundPlaybackPolicy = .pauses
        let looper = AVPlayerLooper(player: q, templateItem: AVPlayerItem(asset: comp))
        return (q, looper, dur.seconds)
    }

    // MARK: Frames and stills (bundled)

    /// Spec v2 §2.1 hero: the 4:3 frame at native resolution (960×720) for clips,
    /// the start still (or the held still) for illustrations.
    static func hero(for media: ExerciseMedia) async -> UIImage? {
        let file: String?
        switch media {
        case .video: file = media.videoStem.map { "frames43/\($0)-hero.jpg" }
        case .stills(let start, _): file = start
        case .hold(let a): file = a
        }
        guard let file, let url = url(file) else { return nil }
        return await decode(url)
    }

    /// The end still of a stills pair, for the hero's tap-to-compare.
    static func endStill(for media: ExerciseMedia) async -> UIImage? {
        guard case .stills(_, let end) = media, let url = url(end) else { return nil }
        return await decode(url)
    }

    /// Downsampled image for lists; cached per file and size.
    static func thumbnail(for media: ExerciseMedia, side: CGFloat) async -> UIImage? {
        let key = "\(media.files.first ?? "")@\(Int(side))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let scale = await MainActor.run { UIScreen.main.scale }
        // 4:3 sources keep their aspect; the tile centre-crops to square.
        let size43 = CGSize(width: side * scale * 4 / 3, height: side * scale)
        let file: String?
        if let still = media.thumbnail {
            file = still
        } else {
            // Re-extracted 4:3 frame at @3x (tools/licensed_media.py); never the clip itself.
            file = media.videoStem.map { "frames43/\($0)-thumb.jpg" }
        }
        guard let file, let url = url(file) else { return nil }
        let image = await UIImage(contentsOfFile: url.path)?.byPreparingThumbnail(ofSize: size43)
        if let image { cache.setObject(image, forKey: key) }
        return image
    }

    private static func decode(_ url: URL) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: url.path)?.preparingForDisplay() }.value
    }
}
