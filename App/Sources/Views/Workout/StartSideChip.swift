import SwiftUI
import LiftCore

/// One arm at a time: "Start with your left today". One tap swaps it for today.
/// In Off mode there's no prompt: a quiet "Side you started" chip with Left and
/// Right, so he can still note which side he started on.
struct StartSideChip: View {
    let state: WorkoutSession.StartSideState
    /// Prompt mode: swap. Off mode: pick that side.
    let onSwap: () -> Void
    let onPick: (BodySide) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if state.prompts, let side = state.shown {
                Button { tap(onSwap) } label: {
                    HStack(spacing: Theme.Spacing.s2) {
                        Image(systemName: "arrow.left.arrow.right").font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .accessibilityHidden(true)
                        Text(StartSide.promptText(side)).fontWeight(.semibold).foregroundStyle(Theme.Colors.textPrimary)
                    }
                    .font(.subheadline)
                    .padding(.horizontal, Theme.Spacing.s3)
                    .frame(minHeight: 36)
                    .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.control))
                    .contentShape(.continuous(Theme.Radius.control))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(StartSide.promptText(side))
                .accessibilityHint("Swaps to your \(side.opposite.word) for today")
            } else if !state.prompts {
                HStack(spacing: Theme.Spacing.s2) {
                    Text(state.shown == nil ? "Side you started" : "Started")
                        .font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                    HStack(spacing: 2) {
                        sideButton(.left)
                        sideButton(.right)
                    }
                    .padding(2)
                    .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.control))
                }
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.crossfade, value: state)
    }

    private func sideButton(_ side: BodySide) -> some View {
        let selected = state.shown == side
        return Button { tap { onPick(side) } } label: {
            Text(side.title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .padding(.horizontal, Theme.Spacing.s3)
                .frame(minHeight: 32)
                .background {
                    if selected { Theme.Colors.bgRaised.clipShape(.continuous(Theme.Radius.control - 2)) }
                }
                .contentShape(.continuous(Theme.Radius.control - 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(side.title) first")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func tap(_ action: () -> Void) {
        Haptics.step()
        action()
    }
}
