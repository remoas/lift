import SwiftUI
import LiftCore

/// Redesign v2 plate diagram under the set editor's weight: both sides of the
/// bar, mirrored, heaviest plates innermost, at most 6 a side (AC 146; the caller
/// shows the grouped caption alone past that). Neutral ink;
/// the caption under it (WeightText.plateLine) carries the words and VoiceOver.
struct PlateDiagram: View {
    let perSide: [Double]
    let unit: WeightUnit
    /// 2 = both sides of a bar or two-point machine, mirrored. 1 = the one peg of a
    /// single-point machine: a base, then the plates stacked on it.
    var points: Int = 2
    static let perRow = 6

    var body: some View {
        Group {
            if points == 1 { peg(Array(perSide.prefix(Self.perRow))) } else { row(Array(perSide.prefix(Self.perRow))) }
        }
        .accessibilityHidden(true)
    }

    /// One load point: the peg is a short bar leaving a base; the heaviest plate sits against it.
    private func peg(_ plates: [Double]) -> some View {
        ZStack {
            Capsule().fill(Theme.Colors.controlStroke).frame(height: 6)
            HStack(spacing: 2) {
                Spacer(minLength: 0)
                RoundedRectangle.smooth(3).fill(Theme.Colors.textSecondary).frame(width: 14, height: 64)
                ForEach(Array(plates.enumerated()), id: \.offset) { _, p in plate(p) }
                collar
                Color.clear.frame(width: 28, height: 1)
                Spacer(minLength: 0)
            }
        }
        .frame(height: 64)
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
