import SwiftUI
import AVFoundation
import LiftCore

/// Where clip bytes come from. Views never build a media path or touch the
/// bundle themselves; swap `MediaStore.clips` to change delivery
/// (design/redesign-v2/clip-delivery-scope.md).
protocol ClipSource: Sendable {
    /// The clip's state right now. Must hand back the original file untouched
    /// (byte-identical), so its C2PA credentials stay valid.
    func state(forClip stem: String) async -> MediaStore.ClipState
    /// Ask for a clip ahead of use. No-op when the bytes are already local.
    func prefetch(_ stems: [String]) async
}

/// CC0 clips shipped inside the app (the 57 workout-free-videos files).
struct BundledClips: ClipSource {
    func state(forClip stem: String) async -> MediaStore.ClipState {
        guard LicensedMedia.videos.contains(stem) else { return .unavailable }
        return MediaStore.url("video/\(stem).mp4").map { .ready($0) } ?? .unavailable
    }
    func prefetch(_ stems: [String]) async {}
}

/// CC0 from the bundle; Grok clips from Apple-hosted packs (when the flag is
/// on and the OS is iOS 26+) or from a local pack folder (DEBUG sideload).
struct CompositeClips: ClipSource {
    let bundled: BundledClips
    let packs: any ClipSource

    func state(forClip stem: String) async -> MediaStore.ClipState {
        #if DEBUG
        if LicensedMedia.grok.contains(stem) {
            // Fixtures: 24d shows the quiet downloading state; 24i is the iOS 17-25 / offline path.
            if Fixtures.mediaMode == .loading { return .downloading }
            if Fixtures.mediaMode == .clipsUnavailable { return .unavailable }
        }
        #endif
        if LicensedMedia.videos.contains(stem) { return await bundled.state(forClip: stem) }
        if LicensedMedia.grok.contains(stem) { return await packs.state(forClip: stem) }
        return .unavailable
    }

    func prefetch(_ stems: [String]) async {
        await packs.prefetch(stems.filter { LicensedMedia.grok.contains($0) })
    }
}

/// The one door to exercise media.
/// - Stills, 4:3 frames, posters and CC0 clips are bundled, so lists and heroes
///   work offline and on first open.
/// - Grok clips go only through `clip(for:)` / `player(for:)`, backed by `clips`.
enum MediaStore {
    enum ClipState: Equatable, Sendable {
        case ready(URL)
        /// Being fetched: the hero shows its frame/poster and a quiet "Downloading form clips".
        case downloading
        /// Not available (offline, iOS 17–25, or no such clip): frame/poster only, no play.
        case unavailable
    }

    /// One resolver so a later `ClipSource` only has to be wired here.
    static let clips: any ClipSource = CompositeClips(bundled: BundledClips(), packs: packSource())

    private static func packSource() -> any ClipSource {
        if MediaPolicy.appleHostedPacks {
            if #available(iOS 26, *) { return ManagedPackClips() }
        }
        #if DEBUG
        return LocalPackClips()
        #else
        // Scope option (a): no Grok clips on iOS 17–25, and on iOS 26 until
        // Apple-hosted packs are turned on in App Store Connect.
        return UnavailablePacks()
        #endif
    }

    private static let cache = NSCache<NSString, UIImage>()

    /// Bundled file under ExerciseMedia/. Never used for Grok clips.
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

    /// First open: start the core (prefetch) pack. The library pack waits until
    /// an exercise detail or today's lifts need it.
    static func prefetchCore() async {
        await clips.prefetch(Array(ClipPacks.core))
    }

    static func prefetch(exercises: [Exercise]) async {
        let media = exercises.compactMap { $0.mediaRef.flatMap(ExerciseMedia.init(key:)) }
        await prefetch(media)
    }

    /// A muted, looping, video-only player: the audio track is dropped, so the
    /// shared audio session is never touched (AC 50). nil when the clip isn't ready.
    ///
    /// The inserted range is the video track's own time range. Sampled CC0 and
    /// Grok files are both 24 fps and about 8 s; Grok files also carry an audio
    /// track a few milliseconds longer than the picture. Using the asset
    /// duration would follow that movie header, which already matches the
    /// video track, so this was not stretching playback into slow motion.
    /// The track range keeps a longer audio edit list from ever padding the picture.
    ///
    /// `automaticallyWaitsToMinimizeStalling` defaults to true. On a local file
    /// that holds `rate` at 0 while `timeControlStatus` is
    /// `.waitingToPlayAtSpecifiedRate`, which feels like a stuck or slow start.
    /// It does not change the picture's rate. `defaultRate` stays 1× here;
    /// the viewer sets it to 0.5× only while that button is selected.
    /// `AVPlayerLooper` calls `play()` at each loop, and `play()` uses `defaultRate`.
    @MainActor
    static func player(for media: ExerciseMedia) async -> (player: AVQueuePlayer, looper: AVPlayerLooper, duration: Double)? {
        guard case .ready(let url) = await clip(for: media) else { return nil }
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let range = try? await track.load(.timeRange),
              range.duration.seconds.isFinite, range.duration.seconds > 0 else { return nil }
        let comp = AVMutableComposition()
        guard let v = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              (try? v.insertTimeRange(range, of: track, at: .zero)) != nil else { return nil }
        v.preferredTransform = (try? await track.load(.preferredTransform)) ?? .identity
        let q = AVQueuePlayer()
        q.isMuted = true
        q.preventsDisplaySleepDuringVideoPlayback = false
        q.audiovisualBackgroundPlaybackPolicy = .pauses
        q.automaticallyWaitsToMinimizeStalling = false
        q.defaultRate = ClipPlayback.normalRate
        let looper = AVPlayerLooper(player: q, templateItem: AVPlayerItem(asset: comp))
        return (q, looper, range.duration.seconds)
    }

    // MARK: Frames, posters and stills (bundled)

    /// Video heroes use the 16:9 end poster (`posters/<stem>-end.jpg`, 1200×676).
    /// `frames43/<stem>-hero.jpg` is a 960×720 centre crop and stays a list
    /// thumbnail only. Stills pairs and holds are unchanged.
    static func hero(for media: ExerciseMedia) async -> UIImage? {
        if let stem = media.videoStem {
            guard let url = url(ClipFraming.heroPoster(stem: stem)) else { return nil }
            return await decode(url)
        }
        let file: String?
        switch media {
        case .video: file = nil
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
        let size43 = CGSize(width: side * scale * 4 / 3, height: side * scale)
        let file: String?
        if let still = media.thumbnail {
            file = still
        } else if let stem = media.videoStem {
            file = url("frames43/\(stem)-thumb.jpg") != nil
                ? "frames43/\(stem)-thumb.jpg"
                : "posters/\(stem)-thumb.jpg"
        } else {
            file = nil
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

/// Grok clips are simply not on this OS / this build (scope option a).
struct UnavailablePacks: ClipSource {
    func state(forClip stem: String) async -> MediaStore.ClipState { .unavailable }
    func prefetch(_ stems: [String]) async {}
}
