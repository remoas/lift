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
/// running under the status bar) from the re-extracted frame, with a 48 pt play that
/// opens the clip viewer (AC 149). Stills show the start position; a tap shows the end.
/// The frame is always bundled, so the hero never waits on a clip (MediaStore).
struct ExerciseHero: View {
    let media: ExerciseMedia

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var end: UIImage?
    @State private var showEnd = false
    @State private var clip: MediaStore.ClipState?
    @State private var showClip = false

    static let aspect: CGFloat = 4.0 / 3.0

    var body: some View {
        Color.clear
            .aspectRatio(Self.aspect, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                ZStack {
                    Theme.Colors.bgSunken
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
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
                if ["24h-clip-credit", "10-clip-credit"].contains(Fixtures.requested) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { showClip = true }
                }
            }
            #endif
    }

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
        case .video: if isClipReady { showClip = true }
        case .stills:
            guard end != nil else { return }
            Haptics.step()
            withAnimation(reduceMotion ? Theme.Motion.fadeReduced : Theme.Motion.crossfade) { showEnd.toggle() }
        case .hold: break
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
        [ex.equipment.label, ex.primaryMuscles.first?.label].compactMap { $0 }.joined(separator: " · ")
    }
}

/// AVPlayerLayer without system controls (no route/volume UI).
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.playerLayer.videoGravity = .resizeAspectFill
        v.playerLayer.player = player
        return v
    }
    func updateUIView(_ v: LayerView, context: Context) { v.playerLayer.player = player }
}
