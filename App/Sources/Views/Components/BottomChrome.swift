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
        if RestDock.usesAccessory {
            // iOS 26: the glass bar and accessory float over the scroll view, so the
            // content is cut at the scroll view's own frame (its top stays open).
            content.mask(alignment: .bottom) {
                Rectangle().padding(.top, -600)
            }
        } else {
            // iOS 17–25: RestDockInset already ends the tab's content above the opaque
            // bar and the docked pill, so there is nothing to mask.
            content
        }
    }
}

extension View {
    func endsAboveBottomChrome() -> some View { modifier(EndsAboveBottomChrome()) }
}
