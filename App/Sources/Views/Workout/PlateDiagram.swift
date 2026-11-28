import SwiftUI
import LiftCore

/// Redesign v2 plate diagram under the set editor's weight: both sides of the
/// bar, mirrored, heaviest plates innermost. More than six plates a side wraps
/// to a second row so the diagram never shrinks past legibility. Neutral ink;
/// the caption under it (WeightText.plateLine) carries the words and VoiceOver.
struct PlateDiagram: View {
    let perSide: [Double]
    let unit: WeightUnit
    static let perRow = 6

    private var rows: [[Double]] {
        stride(from: 0, to: perSide.count, by: Self.perRow).map { Array(perSide[$0..<min($0 + Self.perRow, perSide.count)]) }
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.s2) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, plates in
                row(plates)
            }
        }
        .accessibilityHidden(true)
    }

    private func row(_ plates: [Double]) -> some View {
        ZStack {
            Capsule().fill(Theme.Colors.controlStroke).frame(height: 6)
            HStack(spacing: 2) {
                Spacer(minLength: 0)
                ForEach(Array(plates.reversed().enumerated()), id: \.offset) { _, p in plate(p) }
                collar
                Color.clear.frame(width: 64, height: 1)
                collar
                ForEach(Array(plates.enumerated()), id: \.offset) { _, p in plate(p) }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 64)
    }

    private var collar: some View {
        RoundedRectangle.smooth(2).fill(Theme.Colors.textSecondary).frame(width: 6, height: 18)
    }

    private func plate(_ w: Double) -> some View {
        let lb = unit == .kg ? w * 2.2046 : w
        let h: CGFloat = switch lb {
        case 40...: 62
        case 30..<40: 54
        case 20..<30: 46
        case 9..<20: 36
        case 4..<9: 28
        default: 22
        }
        let width: CGFloat = lb >= 20 ? 12 : 9
        return RoundedRectangle.smooth(3)
            .fill(Theme.Colors.textPrimary.opacity(lb >= 20 ? 1 : 0.7))
            .frame(width: width, height: h)
    }
}
