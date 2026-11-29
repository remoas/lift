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

/// QA B2 (CDO, e153f07): the ONE bottom-chrome rule for every scroll view (Log, Log with
/// rest, History, workout detail, Finish). It replaces fixed bottom paddings.
///
/// - Content margin: `Theme.Spacing.s8` under the last row on top of the system inset, which
///   already is the tab bar and, on iOS 26.1+, the measured rest accessory (iOS 17–25: the
///   root's VStack-sibling pill ends the whole tab above itself, so its real height, even
///   when the pill wraps to two lines, is excluded from the scroll view's frame).
/// - `endsAboveBottomChrome()`: nothing draws under the glass or the pill.
/// - Fixtures: `-LiftScrollEnd` opens scrolled to the end, so QA can see that the last
///   row and Add set stop above the bar.
struct ClearsBottomChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .contentMargins(.bottom, Theme.Spacing.s8, for: .scrollContent)
            .endsAboveBottomChrome()
            .fixtureScrollEnd()
    }
}

struct FixtureScrollEnd: ViewModifier {
    /// True only in DEBUG builds launched with `-LiftScrollEnd`.
    static var active: Bool {
        #if DEBUG
        Fixtures.scrollEnd
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        #if DEBUG
        if Self.active { content.background(ScrollEndProbe().allowsHitTesting(false)) } else { content }
        #else
        content
        #endif
    }
}

#if DEBUG
import UIKit

/// Screenshot fixtures only: after layout settles, scrolls the visible scroll view to its true
/// maximum offset (content + margins + chrome insets), the state a user reaches by scrolling
/// to the end, so QA can check the last row and Add set against the bar.
private struct ScrollEndProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = UIView(); v.isUserInteractionEnabled = false
        // Lazy lists keep growing their contentSize as rows realize (worst at AX sizes), so
        // keep pushing to the true end until the shot is taken (the script waits 8 s).
        for delay in stride(from: 1.0, through: 6.5, by: 0.5) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak v] in
                guard let window = v?.window else { return }
                var found: UIScrollView?
                func walk(_ view: UIView) {
                    if let sv = view as? UIScrollView, !sv.isHidden, sv.alpha > 0.01,
                       sv.bounds.width >= window.bounds.width * 0.8, sv.contentSize.height > sv.bounds.height + 20 {
                        found = sv
                    }
                    view.subviews.forEach(walk)
                }
                walk(window)
                if let sv = found {
                    let y = sv.contentSize.height + sv.adjustedContentInset.bottom - sv.bounds.height
                    sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: max(y, -sv.adjustedContentInset.top)), animated: false)
                }
            }
        }
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
#endif

extension View {
    func clearsBottomChrome() -> some View { modifier(ClearsBottomChrome()) }
    func fixtureScrollEnd() -> some View { modifier(FixtureScrollEnd()) }
}
