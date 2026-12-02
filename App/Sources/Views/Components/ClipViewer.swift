import SwiftUI
import AVKit
import LiftCore

/// Form clip viewer (AC 149): the full 16:9 frame, aspect-fit to the width
/// and centred in the area above the controls. Loops, play/pause, 0.5×, Ember
/// scrubber. No Start/End frame controls. No audio session (AC 50). Reduce
/// Motion does not autoplay. Opens at 1×; 0.5× lasts only while that button
/// is selected. Grok Imagine clips show a "Created with Grok" line in the
/// chrome under the scrub bar, never over the video (Ben, 28 Nov 2026, 2:48pm).
struct ClipViewer: View {
    let media: ExerciseMedia
    var onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var playing = false
    @State private var playback = ClipPlayback()
    @State private var duration: Double = 0
    @State private var elapsed: Double = 0
    @State private var scrubbing = false

    var body: some View {
        VStack(spacing: 0) {
            // Same rectangle as ClipFraming.fittedFrame: 16:9, width of this
            // area, centred. The canvas shows in the bands. The layer is
            // aspect-fit as well, so a frame that is one point off does not crop.
            ZStack {
                Theme.Colors.bgCanvas
                if let player {
                    PlayerLayerView(player: player)
                        .aspectRatio(CGFloat(ClipFraming.clipAspect), contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)
            .background { Theme.Colors.bgCanvas.ignoresSafeArea(edges: .top) }
            .overlay(alignment: .topLeading) {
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
                        playback.toggleHalfSpeed()
                        applyRate()
                    } label: {
                        Text("0.5×")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(playback.halfSpeed ? Theme.Colors.accentText : Theme.Colors.textPrimary)
                            .frame(minWidth: Theme.Size.hit, minHeight: Theme.Size.hit)
                            .background(Theme.Colors.bgSunken, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Half speed")
                    .accessibilityAddTraits(playback.halfSpeed ? .isSelected : [])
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
        .onDisappear {
            playback.reset()
            player?.pause()
        }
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
                        if playing { applyRate() }
                        scrubbing = false
                    }
            )
        }
        .frame(height: Theme.Size.hit)
        .accessibilityLabel("Clip position, \(Int((duration > 0 ? elapsed / duration : 0) * 100)) percent")
    }

    private func toggle() {
        guard player != nil else { return }
        playing.toggle()
        applyRate()
    }

    /// 1× unless 0.5× is selected. `defaultRate` is what `AVPlayerLooper` uses
    /// when it calls `play()` at a loop boundary, so 0.5× does not snap back
    /// to 1× mid-loop, and a later open (after `reset()`) does not stay at 0.5×.
    private func applyRate() {
        guard let player else { return }
        let rate = playback.rate
        player.automaticallyWaitsToMinimizeStalling = false
        player.defaultRate = rate
        if playing {
            player.playImmediately(atRate: rate)
        } else {
            player.pause()
        }
    }

    /// Through MediaStore: a muted, video-only, looping player (AC 50).
    /// Always starts at 1×. Reduce Motion leaves it paused.
    private func prepare() async {
        playback.reset()
        guard let made = await MediaStore.player(for: media) else { return }
        guard !Task.isCancelled else { return }
        duration = made.duration
        looper = made.looper
        player = made.player
        if !reduceMotion {
            playing = true
            applyRate()
        }
    }
}
