import SwiftUI

/// Redesign v2 workout card, drawn row by row as each row's `listRowBackground`
/// so the List keeps its swipe actions, context menus and cell reuse. Every
/// segment is a slice of one bgRaised card with a hairline outer edge; inner
/// edges are clipped away so only the card's outline shows. No shadow (light-mode
/// cards are carried by the hairline and the warm canvas).
struct CardSegment: View {
    enum Position { case top, middle, bottom, single }
    var position: Position
    /// Space under the card's last row, before the next card.
    var gapBelow: CGFloat = Theme.Spacing.s3
    var fill: Color = Theme.Colors.bgRaised
    @Environment(\.colorSchemeContrast) private var contrast

    private var radii: RectangleCornerRadii {
        let r = Theme.Radius.card
        switch position {
        case .top: return .init(topLeading: r, bottomLeading: 0, bottomTrailing: 0, topTrailing: r)
        case .middle: return .init()
        case .bottom: return .init(topLeading: 0, bottomLeading: r, bottomTrailing: r, topTrailing: 0)
        case .single: return .init(topLeading: r, bottomLeading: r, bottomTrailing: r, topTrailing: r)
        }
    }
    private var opensUp: Bool { position == .middle || position == .bottom }
    private var opensDown: Bool { position == .middle || position == .top }

    var body: some View {
        let shape = UnevenRoundedRectangle(cornerRadii: radii, style: .continuous)
        ZStack {
            Theme.Colors.bgCanvas
            shape.fill(fill)
                .overlay(shape.stroke(contrast == .increased ? Theme.Colors.textTertiary : Theme.Colors.cardStroke, lineWidth: contrast == .increased ? 1 : Theme.Size.cardStroke))
                // Push the open edges past the row so their stroke is clipped off.
                .padding(.top, opensUp ? -1 : 0)
                .padding(.bottom, opensDown ? -1 : 0)
                .padding(.bottom, position == .bottom || position == .single ? gapBelow : 0)
                .padding(.horizontal, Theme.Spacing.s4)
        }
        .clipped()
    }
}
