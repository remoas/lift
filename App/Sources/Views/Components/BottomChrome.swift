import SwiftUI

/// QA B2 (CDO, 1b1e3ca): rows on Log and History never sit under the tab bar or
/// the rest accessory / docked pill, at any scroll position or text size.
///
/// The scroll view keeps its system bottom inset (tab bar + accessory on iOS 26,
/// tab bar + the root `safeAreaInset` pill on iOS 17–25) plus `contentMargins`,
/// so the last row scrolls clear. This mask then cuts the content off at the top
/// of that chrome, so nothing shows through the glass or is half-hidden behind an
/// opaque bar mid-scroll. The top is left open so large titles still collapse.
struct EndsAboveBottomChrome: ViewModifier {
    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { g in
                let overhang: CGFloat = 600
                VStack(spacing: 0) {
                    Rectangle().frame(height: max(0, g.size.height - g.safeAreaInsets.bottom) + overhang)
                    Spacer(minLength: 0)
                }
                .offset(y: -overhang)
            }
        }
    }
}

extension View {
    func endsAboveBottomChrome() -> some View { modifier(EndsAboveBottomChrome()) }
}
