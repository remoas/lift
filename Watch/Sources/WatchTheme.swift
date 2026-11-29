import SwiftUI
import UIKit
import LiftCore

/// DESIGN.md dark tokens on the watch (true black canvas; watch.md).
enum WatchTheme {
    static let ember = Color(red: 0xFF / 255, green: 0x8A / 255, blue: 0x3D / 255)
    static let onAccent = Color(red: 0x1A / 255, green: 0x0B / 255, blue: 0x02 / 255)
    static let raised = Color(red: 0x1E / 255, green: 0x1E / 255, blue: 0x21 / 255)
    static let sunken = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x18 / 255)
    static let textPrimary = Color(red: 0xF5 / 255, green: 0xF4 / 255, blue: 0xF1 / 255)
    static let textSecondary = Color(red: 0xA6 / 255, green: 0xA3 / 255, blue: 0x9E / 255)
    static let textTertiary = Color(red: 0x8E / 255, green: 0x8B / 255, blue: 0x86 / 255)
    static let separator = Color(red: 0x2C / 255, green: 0x2C / 255, blue: 0x30 / 255)

    static let inset: CGFloat = 10
    /// The page dots moved to the bottom (QA 2, item 4): nothing on the trailing edge.
    static let trailingInset: CGFloat = 10
    /// Above the rounded bottom so a primary keeps its corners (QA 1, item 3).
    static var bottomGap: CGFloat { isLarge ? 14 : 10 }
    /// Pager pages: the primary sits above the bottom page dots (watch mock .dots).
    static var pagerGap: CGFloat { isLarge ? 22 : 15 }
    static var dotsBottom: CGFloat { isLarge ? 8 : 5 }
    static var dotSize: CGFloat { isLarge ? 5 : 4 }
    /// 44 pt everywhere (AC 72, 75; QA 1, item 13).
    static let primaryHeight: CGFloat = 44
    static let buttonRadius: CGFloat = 14

    /// 45 / 49 mm get the larger step (watch.md §3).
    static var isLarge: Bool { WKInterfaceDeviceWidth.value >= 198 }

    /// Spec v2 AC 159: SF Compact Rounded heavy for numbers.
    static func hero(_ size: CGFloat) -> Font { .system(size: isLarge ? size * 1.15 : size, weight: .heavy, design: .rounded).monospacedDigit() }
}

import WatchKit
enum WKInterfaceDeviceWidth {
    static let value = WKInterfaceDevice.current().screenBounds.width
}

/// Signature 1, "the bar": 4 pt Ember, 2 pt radius, 3 pt below the baseline.
struct TheBar: ViewModifier {
    var on = true
    var dimmed = false
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottomLeading) {
            if on {
                RoundedRectangle(cornerRadius: 2)
                    .fill(WatchTheme.ember.opacity(dimmed ? 0.5 : 1))
                    .frame(height: 4)
                    .offset(y: 7)
            }
        }
        .padding(.bottom, on ? 7 : 0)
    }
}

extension View {
    func theBar(_ on: Bool = true, dimmed: Bool = false) -> some View { modifier(TheBar(on: on, dimmed: dimmed)) }
}

/// Edge-to-edge 44 pt Ember primary (the screen's one fill).
struct WatchPrimaryStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: WatchTheme.primaryHeight)
            .foregroundStyle(WatchTheme.onAccent)
            .background(WatchTheme.ember.opacity(configuration.isPressed ? 0.8 : (isEnabled ? 1 : 0.45)),
                        in: RoundedRectangle(cornerRadius: WatchTheme.buttonRadius, style: .continuous))
    }
}

/// 44 pt chip: raised fill, primary text (+30s and Skip alike; QA 1, item 12).
struct WatchChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium).monospacedDigit())
            .foregroundStyle(WatchTheme.textPrimary)
            .frame(maxWidth: .infinity, minHeight: WatchTheme.primaryHeight)
            .background(WatchTheme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// The agreed Crown focus: an Ember ring on the number the Crown is changing
/// (the system green ring is turned off).
struct CrownFocusRing: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 3)
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(WatchTheme.ember, lineWidth: 2)
                    .opacity(on ? 1 : 0)
            }
    }
}

/// Titles: two lines, then scale to 90 %, and only then truncate (CDO).
extension Text {
    /// `lines: 1` (40/41 mm counting, tight pages) scales to 80 % before truncating.
    /// The limit is set here, not after: an outer .lineLimit can't override this one.
    func watchTitle(lines: Int = 2) -> some View {
        self.font(.system(size: WatchTheme.isLarge ? 19 : 17, weight: .semibold))
            .foregroundStyle(WatchTheme.textPrimary)
            .lineLimit(lines).minimumScaleFactor(lines == 1 ? 0.8 : 0.9)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Secondary copy that wraps instead of ellipsizing (QA 1, item 5).
    func watchCaption(_ color: Color = WatchTheme.textSecondary) -> some View {
        self.font(.caption2).foregroundStyle(color).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// A pinned control at the bottom: 44 pt, edge to edge, clear of the rounded
    /// corners. The content (usually a ScrollView) ends above it and clips there,
    /// so nothing runs under the button (QA 2, items 2 and 3).
    func pinnedBottom<B: View>(pager: Bool = false, @ViewBuilder _ bottom: () -> B) -> some View {
        VStack(spacing: 6) {
            frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
            bottom()
                .padding(.horizontal, WatchTheme.inset)
                .padding(.bottom, pager ? 0 : WatchTheme.bottomGap)
            if pager {
                // Dots in the bottom gap, under the button (QA 2, item 4):
                // button → dots → glass adds up to pagerGap.
                PageDotsSlot()
                    .padding(.top, WatchTheme.pagerGap - WatchTheme.dotsBottom - WatchTheme.dotSize - 6)
                    .padding(.bottom, WatchTheme.dotsBottom)
            }
        }
        // Measured from the glass, not the system's bottom bar area.
        .ignoresSafeArea(.container, edges: .bottom)
    }
}

/// Text metrics for laying out a page before it's drawn (QA 3): SwiftUI's
/// caption2 / footnote / system fonts are the UIKit fonts of the same style.
enum WatchFit {
    static var caption2: UIFont { .preferredFont(forTextStyle: .caption2) }
    static var footnoteSemibold: UIFont { .systemFont(ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: .semibold) }
    static var title: UIFont { .systemFont(ofSize: WatchTheme.isLarge ? 19 : 17, weight: .semibold) }
    /// Matches WatchTheme.hero (rounded has the same line height as the system face).
    static func hero(_ size: CGFloat) -> UIFont { .systemFont(ofSize: WatchTheme.isLarge ? size * 1.15 : size, weight: .heavy) }

    static func line(_ f: UIFont) -> CGFloat { ceil(f.lineHeight) }

    /// Wrapped height at `width`, at most `lines` lines; a little wider-set than
    /// SwiftUI (monospaced digits) so the estimate errs tall.
    static func height(_ s: String, _ f: UIFont, width: CGFloat, lines: Int? = nil) -> CGFloat {
        let r = (s as NSString).boundingRect(with: CGSize(width: max(width - 2, 1), height: .greatestFiniteMagnitude),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading],
                                             attributes: [.font: f], context: nil)
        let n = max(1, Int((ceil(r.height) / f.lineHeight).rounded()))
        return CGFloat(lines.map { min(n, $0) } ?? n) * line(f)
    }
}

// MARK: Spec v2 AC 159: thumbnail and the new-best moment

/// A 30 pt exercise thumbnail from the Watch bundle (Thumbs/, made by
/// tools/make_surface_thumbs.py); custom exercises get the region symbol.
struct WatchThumb: View {
    let libraryID: String?
    static let side: CGFloat = 30
    /// Thumb plus its gap: the header width the title gives up.
    static let footprint: CGFloat = side + 8

    var body: some View {
        ZStack {
            if let img = Self.image(libraryID) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                WatchTheme.raised
                Image(systemName: SurfaceMedia.regionSymbol(libraryID: libraryID))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(WatchTheme.textPrimary)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .accessibilityHidden(true)
    }

    private static var cache: [String: UIImage] = [:]
    static func image(_ libraryID: String?) -> UIImage? {
        guard let name = SurfaceMedia.thumbName(libraryID: libraryID) else { return nil }
        if let hit = cache[name] { return hit }
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Thumbs"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache[name] = img
        return img
    }

    /// 45/49 mm always. 40/41 mm only when the title still fits the `lines` it is
    /// given beside the thumbnail (AC 159: omit it rather than ellipsize or wrap past
    /// two lines); the estimate is padded so it errs toward omitting.
    static func shows(name: String, width: CGFloat, lines: Int = 2) -> Bool {
        if WatchTheme.isLarge { return true }
        let f = WatchFit.title
        return WatchFit.height(name, f, width: width - footprint - 6) <= CGFloat(lines) * WatchFit.line(f)
    }
}

/// The new-best moment: Ember at the bottom fading to black behind the text, so
/// white type stays on the dark end. Always-On drops it to black (luminance must
/// fall); it lasts as long as the store shows the best (2 s, under the phone's 4 s).
struct NewBestBackground: View {
    var dimmed: Bool
    var body: some View {
        if dimmed {
            Color.black
        } else {
            RadialGradient(colors: [WatchTheme.ember, WatchTheme.ember.opacity(0.45), .black],
                           center: UnitPoint(x: 0.5, y: 1.25), startRadius: 0, endRadius: 210)
        }
    }
}