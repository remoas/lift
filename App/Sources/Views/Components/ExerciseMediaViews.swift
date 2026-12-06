import SwiftUI
import AVKit
import LiftCore

/// List tile: the exercise's still, or a muscle-region glyph on a tinted tile.
struct ExerciseThumb: View {
    let mediaRef: String?
    let primary: [MuscleGroup]
    var side: CGFloat = Theme.Size.thumb

    @State private var image: UIImage?
    @State private var failed = false

    /// Redesign v2: only licensed imagery (CC0 stills and CC0 clips) becomes a
    /// thumbnail; a generated clip shows the region tile instead.
    private var media: ExerciseMedia? {
        mediaRef.flatMap(ExerciseMedia.init(key:)).flatMap { $0.isLicensedImagery ? $0 : nil }
    }
    private var radius: CGFloat { Theme.Radius.thumb(side) }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .transition(.opacity)
            } else if media != nil, !failed {
                // Skeleton while the licensed frame decodes (no glyph flash).
                RoundedRectangle.smooth(radius).fill(Theme.Colors.bgSunken)
            } else {
                // Spec v2 AC 140: no-media symbol tile on accentSoft, textPrimary ink,
                // same size and radius as a photo; the symbol is the muscle region's.
                RoundedRectangle.smooth(radius).fill(Theme.Colors.accentSoft)
                Image(systemName: Theme.Symbols.region(primary.first?.region))
                    .font(.system(size: side * 0.42, weight: .medium))
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.continuous(radius))
        .accessibilityHidden(true)
        .task(id: mediaRef) {
            guard let media else { image = nil; return }
            image = await MediaStore.thumbnail(for: media, side: side)
            failed = image == nil
        }
    }
}

/// AC 152: the exercise detail hero. Full-bleed 4:3 (393 × 295 pt on a 6.1" phone,
/// running under the status bar). A clip's still is the 16:9 poster, aspect-fit
/// in that box so the athlete and the equipment are not cropped; the sunken
/// colour fills the bands. A 16:9 outer box would put the centred 48 pt play
/// control under the navigation bar. Stills show the start position; a tap
/// shows the end. The still is always bundled, so the hero never waits on a clip.
struct ExerciseHero: View {
    let media: ExerciseMedia

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var end: UIImage?
    @State private var showEnd = false
    @State private var clip: MediaStore.ClipState?
    @State private var showClip = false
    /// Set when a tap finds the clip cannot load. The line is the response.
    @State private var clipUnavailable = false

    static let aspect: CGFloat = CGFloat(ClipFraming.heroOuterAspect)

    var body: some View {
        Color.clear
            .aspectRatio(Self.aspect, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                ZStack {
                    Theme.Colors.bgSunken
                    if let image {
                        Image(uiImage: image).resizable()
                            .aspectRatio(contentMode: showsFullClipFrame ? .fit : .fill)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .transition(.opacity)
                    }
                    if let end {
                        Image(uiImage: end).resizable().scaledToFill()
                            .opacity(showEnd ? 1 : 0)
                    }
                }
            }
            .clipped()
            .overlay { centre }
            .overlay(alignment: .bottomLeading) { caption }
            .contentShape(Rectangle())
            .onTapGesture { tap() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(accessibilityText)
            .task(id: media) { await load() }
            .fullScreenCover(isPresented: $showClip) {
                ClipViewer(media: media, onClose: { showClip = false })
            }
            #if DEBUG
            .onAppear {
                if ["24h-clip-credit", "10-clip-credit", "cv-viewer-squat"].contains(Fixtures.requested) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showClip = true }
                }
                if Fixtures.requested == "cv-unavailable" { clipUnavailable = true }
            }
            #endif
    }

    /// Video heroes show the whole 16:9 poster. Stills pairs stay fill, as before.
    private var showsFullClipFrame: Bool { media.videoStem != nil }

    private var isClipReady: Bool {
        if case .ready = clip { return true }
        return false
    }

    @ViewBuilder private var centre: some View {
        if case .video = media, isClipReady {
            Button { showClip = true } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .frame(width: 48, height: 48)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play form clip")
        } else if case .video = media {
            // Fills the hero so a tap answers before the play glyph exists.
            // Once the quiet line is up, that line is the accessible text.
            Button(action: tap) { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(clip == .downloading ? "Downloading form clips" : "Play form clip")
                .accessibilityHidden(clipUnavailable || clip == .downloading)
        }
    }

    /// Quiet states only: the frame stays; no spinner, no error.
    @ViewBuilder private var caption: some View {
        if case .video = media, clip == .downloading {
            Text("Downloading form clips")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.horizontal, Theme.Spacing.s3)
                .frame(minHeight: 32)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(Theme.Spacing.s3)
        } else if case .video = media, clipUnavailable, clip == .unavailable {
            Text("Clip isn't available")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.Colors.textPrimary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.Spacing.s3)
                .frame(minHeight: 32)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(Theme.Spacing.s3)
                .accessibilityLabel("Clip isn't available")
        } else if case .stills = media, end != nil {
            Text(showEnd ? "End" : "Start")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.horizontal, Theme.Spacing.s3)
                .frame(minHeight: 32)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(Theme.Spacing.s3)
                .accessibilityHidden(true)
        }
    }

    private var accessibilityText: String {
        switch media {
        case .video: return "Form clip frame"
        case .stills: return "Demonstration, \(showEnd ? "end" : "start") position"
        case .hold: return "Demonstration"
        }
    }

    private func tap() {
        switch media {
        case .video: Task { await respondToClipTap() }
        case .stills:
            guard end != nil else { return }
            Haptics.step()
            withAnimation(reduceMotion ? Theme.Motion.fadeReduced : Theme.Motion.crossfade) { showEnd.toggle() }
        case .hold: break
        }
    }

    /// Ready: open the viewer, which starts at 1× unless Reduce Motion is on.
    /// Not available: a quiet line, instead of a tap that does nothing.
    /// Downloading already shows its own line.
    private func respondToClipTap() async {
        let state: MediaStore.ClipState
        if let clip {
            state = clip
        } else {
            state = await MediaStore.clip(for: media)
            clip = state
        }
        switch state {
        case .ready:
            showClip = true
        case .unavailable:
            withAnimation(reduceMotion ? nil : Theme.Motion.crossfade) { clipUnavailable = true }
        case .downloading:
            break
        }
    }

    private func load() async {
        let img = await MediaStore.hero(for: media)
        withAnimation(reduceMotion ? nil : Theme.Motion.crossfade) { image = img }
        end = await MediaStore.endStill(for: media)
        if case .video = media {
            clip = await MediaStore.clip(for: media)
            if clip == .downloading { await MediaStore.prefetch([media]) ; clip = await MediaStore.clip(for: media) }
        }
    }
}

/// AC 153: no media. Standard nav, a 56 pt symbol tile, the name, and the
/// equipment · muscle line. Never an empty hero, never a collapsed blank.
struct CompactExerciseHeader: View {
    let exercise: Exercise

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.s4) {
            ExerciseThumb(mediaRef: nil, primary: exercise.primaryMuscles, side: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name).font(Theme.Fonts.title).foregroundStyle(Theme.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ExerciseHeaderText.detail(exercise)).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

enum ExerciseHeaderText {
    /// "Barbell · Mid chest"
    @MainActor static func detail(_ ex: Exercise) -> String {
        [ex.equipment.setupLabel, ex.primaryMuscles.first?.label].compactMap { $0 }.joined(separator: " · ")
    }
}

/// AVPlayerLayer without system controls (no route/volume UI).
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    /// nil = the clip framing rule (aspect-fit). The Log hero passes `.aspectFill` (decorative, no controls).
    var gravity: ClipFraming.VideoGravity? = nil
    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.isOpaque = false
        v.backgroundColor = .clear
        applyGravity(v.playerLayer)
        v.playerLayer.backgroundColor = UIColor.clear.cgColor
        v.playerLayer.player = player
        return v
    }
    func updateUIView(_ v: LayerView, context: Context) {
        applyGravity(v.playerLayer)
        v.playerLayer.player = player
    }
    /// Bands outside the 16:9 frame are the canvas behind this view, not a black fill.
    private func applyGravity(_ layer: AVPlayerLayer) {
        switch gravity ?? ClipFraming.videoGravity {
        case .aspectFit: layer.videoGravity = .resizeAspect
        case .aspectFill: layer.videoGravity = .resizeAspectFill
        }
    }
}

/// Squint fix L1: the Log tab's first-second image. A muted, looping, video-only clip
/// (3:2, `Theme.Radius.media`) above the empty-state sentence. Decorative: no controls,
/// no gestures, hidden from VoiceOver. Bundled CC0 clips only (`AmbientHero`), so no
/// network and no "Created with Grok" credit is needed. Reduce Motion or Low Power
/// Mode rest on the End poster and never play. If the poster is missing, it becomes the app mark (fallback B).
struct LogHeroView: View {
    let media: ExerciseMedia

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var poster: UIImage?
    @State private var loop: (player: AVQueuePlayer, looper: AVPlayerLooper)?
    @State private var failed = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var forcedReduceMotion: Bool {
        #if DEBUG
        return Fixtures.requested == "01j-log-empty-reduce-motion"
        #else
        return false
        #endif
    }
    private var forcedFallback: Bool {
        #if DEBUG
        return Fixtures.requested == "01i-log-empty-fallback"
        #else
        return false
        #endif
    }
    private var plays: Bool {
        AmbientHero.playsClip(reduceMotion: reduceMotion || forcedReduceMotion, lowPower: lowPower)
    }
    /// 3:2; wider (3:1) at accessibility sizes so "Add exercise" stays on screen.
    private var aspect: CGFloat { typeSize.isAccessibilitySize ? 3 : Theme.Size.mediaAspect }

    var body: some View {
        Group {
            if failed || forcedFallback { appMark } else { hero }
        }
        .task(id: media) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            if !plays { loop?.player.pause() } else { loop?.player.play() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, plays { loop?.player.play() } else { loop?.player.pause() }
        }
        .onDisappear { loop?.player.pause() }
        .onAppear { if plays { loop?.player.play() } }
    }

    private var hero: some View {
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                ZStack {
                    Theme.Colors.bgSunken
                    if let poster {
                        Image(uiImage: poster).resizable().scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .transition(.opacity)
                    }
                    if plays, let loop {
                        PlayerLayerView(player: loop.player, gravity: .aspectFill)
                    }
                }
            }
            .clipShape(.continuous(Theme.Radius.media))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Fallback B: the app mark at 64 pt above the sentence. No spinner, no blank gap.
    private var appMark: some View {
        Image("AppMark")
            .resizable()
            .frame(width: 64, height: 64)
            .clipShape(.continuous(14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func load() async {
        poster = nil; loop = nil; failed = false
        guard !forcedFallback else { return }
        // The poster is bundled, so there is no network wait: a missing poster is the
        // failure case and goes straight to the app mark (fallback B).
        let image = await MediaStore.hero(for: media)
        guard let image else { failed = true; return }
        withAnimation(reduceMotion ? nil : Theme.Motion.crossfade) { poster = image }
        guard plays, let made = await MediaStore.player(for: media) else { return }
        loop = (made.player, made.looper)
        made.player.play()
    }
}
