import SwiftUI
import AVKit
import LiftCore

/// Full-bleed form clip viewer (AC 149): loops, play/pause, 0.5×, Ember scrubber.
/// No Start/End frame controls. No audio session (AC 50). Reduce Motion does
/// not autoplay. Grok Imagine clips show a "Created with Grok" line in the
/// chrome under the scrub bar, never over the video (Ben, 28 Nov 2026, 2:48pm).
struct ClipViewer: View {
    let media: ExerciseMedia
    var onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var playing = false
    @State private var halfSpeed = false
    @State private var duration: Double = 0
    @State private var elapsed: Double = 0
    @State private var scrubbing = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Theme.Colors.bgCanvas
                if let player {
                    PlayerLayerView(player: player)
                        .ignoresSafeArea(edges: .top)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: toggle)
                        .accessibilityHidden(true)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .frame(width: Theme.Size.hit, height: Theme.Size.hit)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(.leading, Theme.Spacing.s4)
                .padding(.top, Theme.Spacing.s3)
                .accessibilityLabel("Close clip")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Colors.bgCanvas)

            // Chrome below the video, so the credit never covers the loop.
            VStack(alignment: .leading, spacing: Theme.Spacing.s3) {
                scrubber
                HStack(spacing: Theme.Spacing.s4) {
                    Button(action: toggle) {
                        Image(systemName: playing ? "pause.fill" : "play.fill")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .frame(width: Theme.Size.hit, height: Theme.Size.hit)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(playing ? "Pause" : "Play")
                    Button {
                        halfSpeed.toggle()
                        player?.rate = playing ? (halfSpeed ? 0.5 : 1) : 0
                    } label: {
                        Text("0.5×")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(halfSpeed ? Theme.Colors.accentText : Theme.Colors.textPrimary)
                            .frame(minWidth: Theme.Size.hit, minHeight: Theme.Size.hit)
                            .background(Theme.Colors.bgSunken, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Half speed")
                    .accessibilityAddTraits(halfSpeed ? .isSelected : [])
                    Spacer(minLength: 0)
                    if duration > 0 {
                        Text("\(RestCountdown.format(elapsed)) · \(RestCountdown.format(duration))")
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                if media.isGrokClip {
                    Text("Created with Grok")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .accessibilityLabel("Created with Grok")
                }
            }
            .padding(.horizontal, Theme.Spacing.s5)
            .padding(.top, Theme.Spacing.s3)
            .padding(.bottom, Theme.Spacing.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Colors.bgRaised)
        }
        .background(Theme.Colors.bgRaised)
        .task { await prepare() }
        .onDisappear { player?.pause() }
        .onReceive(Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()) { _ in
            guard !scrubbing, let player, duration > 0 else { return }
            elapsed = player.currentTime().seconds
        }
    }

    private var scrubber: some View {
        GeometryReader { geo in
            let progress = duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Colors.bgSunken)
                Capsule().fill(Theme.Colors.accent)
                    .frame(width: max(4, geo.size.width * progress))
            }
            .frame(height: 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        guard duration > 0 else { return }
                        scrubbing = true
                        elapsed = min(max(g.location.x / max(geo.size.width, 1), 0), 1) * duration
                    }
                    .onEnded { _ in
                        player?.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600),
                                     toleranceBefore: .zero, toleranceAfter: .zero)
                        if playing { player?.rate = halfSpeed ? 0.5 : 1 }
                        scrubbing = false
                    }
            )
        }
        .frame(height: Theme.Size.hit)
        .accessibilityLabel("Clip position, \(Int((duration > 0 ? elapsed / duration : 0) * 100)) percent")
    }

    private func toggle() {
        guard let player else { return }
        if playing {
            player.pause()
            playing = false
        } else {
            player.rate = halfSpeed ? 0.5 : 1
            playing = true
        }
    }

    /// Video-only composition: the audio track is stripped, so there is no
    /// audio and the shared audio session is never touched (AC 50).
    private func prepare() async {
        guard case .video(let file) = media, let url = MediaStore.url(file) else { return }
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let dur = try? await asset.load(.duration) else { return }
        duration = dur.seconds
        let comp = AVMutableComposition()
        guard let v = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              (try? v.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: track, at: .zero)) != nil else { return }
        v.preferredTransform = (try? await track.load(.preferredTransform)) ?? .identity
        let q = AVQueuePlayer()
        q.isMuted = true
        q.preventsDisplaySleepDuringVideoPlayback = false
        q.audiovisualBackgroundPlaybackPolicy = .pauses
        looper = AVPlayerLooper(player: q, templateItem: AVPlayerItem(asset: comp))
        player = q
        if !reduceMotion { toggle() }
    }
}
