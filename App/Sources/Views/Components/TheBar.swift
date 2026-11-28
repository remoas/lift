import SwiftUI

/// "The bar": a 4 pt rounded Ember underline, 3 pt below the baseline, under the
/// one number or word that matters on a screen. Draws left to right on appear.
struct TheBar: ViewModifier {
    /// false fades the bar out (fadeReduced) so only one bar is ever on screen.
    var visible: Bool = true
    /// Ember by default; onAccent on an Ember fill (redesign v2: never Ember on Ember).
    var color: Color = Theme.Colors.accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottomLeading) {
                Capsule(style: .continuous)
                    .fill(color)
                    .frame(height: Theme.Size.bar)
                    .scaleEffect(x: drawn || reduceMotion ? 1 : 0, anchor: .leading)
                    .opacity((reduceMotion && !drawn) || !visible ? 0 : 1)
                    .animation(Theme.Motion.fadeReduced, value: visible)
                    .offset(y: 3 + Theme.Size.bar)
                    .accessibilityHidden(true)
            }
            .onAppear {
                withAnimation(reduceMotion ? Theme.Motion.crossfade : Theme.Motion.barDraw) { drawn = true }
            }
    }
}

extension View {
    func theBar(visible: Bool = true, color: Color = Theme.Colors.accent) -> some View { modifier(TheBar(visible: visible, color: color)) }
}
