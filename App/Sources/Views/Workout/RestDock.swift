import SwiftUI
import LiftCore

/// Redesign v2 rest dock (Ben's pick: a bold ring docked at the bottom that
/// expands to full screen, replacing the thin rest line). Docked at the root so
/// it follows you across Log, Food and History:
/// - iOS 26.1+: the tab bar's bottom accessory (glass, sits above the tab bar,
///   shrinks to ring + time when the tab bar minimises).
/// - Earlier: a card inset at the bottom of each tab, under the tab's own
///   floating controls (the Food mic pill stacks above it, never under).
/// The ring is an Ember progress stroke (`Theme.Colors.restRing`; a stroke, never a
/// fill, AC 145); +30s and Skip are neutral.
@Observable
@MainActor
final class RestDock {
    static let shared = RestDock()
    /// Today's workout (never a past one logged from History; that keeps its own bar).
    var session: WorkoutSession?
    /// The full-screen rest view.
    var showFull = false

    var isActive: Bool {
        guard let session else { return false }
        return session.rest != nil || session.restDoneText != nil
    }

    /// The accessory exists from iOS 26.1 (`tabViewBottomAccessory(isEnabled:)`).
    static var usesAccessory: Bool {
        if #available(iOS 26.1, *) { return true }
        return false
    }

    /// Room a toast leaves above the dock (it never covers it).
    var toastClearance: CGFloat {
        guard isActive else { return 0 }
        return Self.usesAccessory ? 60 : 88
    }

    func open() {
        guard session?.rest != nil else { return }
        showFull = true
    }
}

/// Draining ring: full at the start of rest, empty at zero.
struct RestRing: View {
    let progress: Double
    var lineWidth: CGFloat = 5

    var body: some View {
        ZStack {
            Circle().stroke(Theme.Colors.separator, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, progress)))
                .stroke(Theme.Colors.restRing, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

private extension WorkoutSession {
    func restLabel(_ remaining: TimeInterval) -> String { "Rest, \(Int(remaining.rounded(.up))) seconds left" }

    /// AC 145: "Rest · then set 3", or "Rest · then Shoulder Press" when the next set is another lift's.
    var restThenLine: String? {
        guard let next = currentSet, let ex = next.exercise else { return nil }
        let sets = groups.first { $0.exercise === ex }?.sets ?? []
        let n = (sets.firstIndex { $0 === next } ?? 0) + 1
        let lastEx = groups.flatMap(\.sets).filter(\.isDone).max { ($0.doneAt ?? .distantPast) < ($1.doneAt ?? .distantPast) }?.exercise
        return lastEx == nil || lastEx === ex ? "Rest · then set \(n)" : "Rest · then \(ex.name)"
    }
}

/// Docked card (iOS 17 to 26.0, and a past workout's own bar).
struct RestDockBar: View {
    let session: WorkoutSession
    /// false for a past workout: no full-screen view.
    var opensFull = true

    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// AC 145: 26 pt m:ss at Large, scaled, capped.
    @ScaledMetric(relativeTo: .title) private var timeScaled: CGFloat = 26
    private var timeFont: Font { .system(size: min(timeScaled, 40), weight: .bold, design: .rounded).monospacedDigit() }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
            if let countdown = session.rest {
                TimelineView(.periodic(from: .now, by: reduceMotion ? 1 : 0.1)) { ctx in
                    let remaining = countdown.remaining(at: ctx.date)
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s2))
                        : AnyLayout(HStackLayout(spacing: Theme.Spacing.s3))
                    layout {
                        Button { if opensFull { RestDock.shared.open() } } label: {
                            HStack(spacing: Theme.Spacing.s3) {
                                RestRing(progress: countdown.progress(at: ctx.date), lineWidth: 5)
                                    .frame(width: 48, height: 48)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(RestCountdown.format(remaining))
                                        .font(timeFont)
                                        .foregroundStyle(Theme.Colors.textPrimary)
                                    if let next = session.restThenLine {
                                        Text(next)
                                            .font(Theme.Fonts.secondary)
                                            .foregroundStyle(Theme.Colors.textSecondary)
                                            // QA: wraps (never "then se…"); the pill grows and the list
                                            // above it ends higher, since the pill is its sibling.
                                            .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(session.restLabel(remaining) + (session.restNextText.map { ". Next \($0)" } ?? ""))
                        .accessibilityHint(opensFull ? "Opens the rest timer" : "")
                        .accessibilityAddTraits(.updatesFrequently)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        HStack(spacing: Theme.Spacing.s2) {
                            Button("+30s") { session.adjustRest(by: 30) }.buttonStyle(ChipStyle())
                                .accessibilityLabel("Rest 30 seconds more, this break only")
                            Button("Skip") { session.skipRest(toasts: toasts) }.buttonStyle(ChipStyle())
                                .accessibilityLabel("Skip rest")
                        }
                    }
                }
            } else if let done = session.restDoneText {
                Label(done, systemImage: "checkmark.circle.fill")
                    .font(Theme.Fonts.bodyEmphasis)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if let caption = session.restCaption {
                Text(caption)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Theme.Spacing.s3)
        .padding(.vertical, Theme.Spacing.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(Theme.Radius.card, fill: Theme.Colors.bgRaised2, float: true)
        .liftZoomSource(.rest, radius: Theme.Radius.card)
    }
}

/// iOS 26.1+ bottom accessory: ring, time, Next, +30s, Skip; ring and time only inline.
@available(iOS 26.1, *)
struct RestDockAccessory: View {
    let session: WorkoutSession

    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if let countdown = session.rest {
                TimelineView(.periodic(from: .now, by: reduceMotion ? 1 : 0.1)) { ctx in
                    let remaining = countdown.remaining(at: ctx.date)
                    HStack(spacing: Theme.Spacing.s2) {
                        Button { RestDock.shared.open() } label: {
                            HStack(spacing: Theme.Spacing.s2) {
                                RestRing(progress: countdown.progress(at: ctx.date), lineWidth: 3.5)
                                    .frame(width: 28, height: 28)
                                Text(RestCountdown.format(remaining))
                                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                                    .foregroundStyle(Theme.Colors.textPrimary)
                                if placement != .inline, let next = session.restThenLine {
                                    // The accessory is one line tall: at accessibility sizes it says
                                    // "Set 3", never "Rest · then s…" (QA).
                                    Text(typeSize.isAccessibilitySize ? next.replacingOccurrences(of: "Rest · then ", with: "").capitalizedFirst : next)
                                        .font(.footnote)
                                        .foregroundStyle(Theme.Colors.textSecondary)
                                        .lineLimit(1).minimumScaleFactor(0.6)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(session.restLabel(remaining) + (session.restNextText.map { ". Next \($0)" } ?? ""))
                        .accessibilityHint("Opens the rest timer")
                        Spacer(minLength: 0)
                        if placement != .inline {
                            Button("+30s") { session.adjustRest(by: 30) }
                                .accessibilityLabel("Rest 30 seconds more, this break only")
                            Button("Skip") { session.skipRest(toasts: toasts) }
                                .accessibilityLabel("Skip rest")
                        }
                    }
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .buttonStyle(.plain)
                }
            } else if let done = session.restDoneText {
                Label(done, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, Theme.Spacing.s4)
        .liftZoomSource(.rest, radius: 24)
    }
}

/// Full-screen rest: 268 pt ring, the time large, +30s, Skip rest, and Up next.
/// A large sheet, so swipe-down (or the chevron) puts it back in the dock.
struct RestFullView: View {
    let session: WorkoutSession

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var timeScaled: CGFloat = 80
    private var timeSize: CGFloat { min(timeScaled, 112) }

    var body: some View {
        VStack(spacing: Theme.Spacing.s5) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(width: Theme.Size.hit, height: Theme.Size.hit)
                        .background(Theme.Colors.bgSunken, in: Circle())
                }
                .accessibilityLabel("Close rest timer")
                Spacer()
                Text("Rest").font(.headline).foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Color.clear.frame(width: Theme.Size.hit, height: Theme.Size.hit)
            }
            Spacer(minLength: 0)
            if let countdown = session.rest {
                TimelineView(.periodic(from: .now, by: reduceMotion ? 1 : 0.1)) { ctx in
                    let remaining = countdown.remaining(at: ctx.date)
                    ZStack {
                        RestRing(progress: countdown.progress(at: ctx.date), lineWidth: 14)
                            .frame(width: 268, height: 268)
                        VStack(spacing: Theme.Spacing.s1) {
                            Text(RestCountdown.format(remaining))
                                .font(Theme.Fonts.numeralHero(timeSize))
                                .foregroundStyle(Theme.Colors.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                            Text("of \(RestCountdown.format(countdown.total))")
                                .font(Theme.Fonts.secondary)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                        .frame(width: 220)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Rest, \(Int(remaining.rounded(.up))) seconds left of \(RestCountdown.format(countdown.total))")
                    .accessibilityAddTraits(.updatesFrequently)
                }
                HStack(spacing: Theme.Spacing.s3) {
                    Button("+30s") { session.adjustRest(by: 30) }
                        .buttonStyle(RestActionStyle())
                        .accessibilityLabel("Rest 30 seconds more, this break only")
                    Button("Skip rest") { session.skipRest(toasts: toasts) }
                        .buttonStyle(RestActionStyle())
                }
            } else if let done = session.restDoneText {
                Label(done, systemImage: "checkmark.circle.fill")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 0)
            upNext
        }
        .padding(.horizontal, Theme.Spacing.s5)
        .padding(.top, Theme.Spacing.s3)
        .padding(.bottom, Theme.Spacing.s4)
        .background(Theme.Colors.bgCanvas)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Colors.bgCanvas)
        .presentationCornerRadius(Theme.Radius.sheet)
    }

    @ViewBuilder private var upNext: some View {
        if let next = session.currentSet, let ex = next.exercise {
            let sets = session.groups.first { $0.exercise === ex }?.sets ?? []
            let number = (sets.firstIndex { $0 === next } ?? 0) + 1
            let unit = session.unit(for: ex)
            let load = next.needsWeight ? LoadText.addLoad(unit: next.unit) : LoadText.pair(weight: next.weight, unit: next.unit, reps: next.reps, kind: ex.loadKind)
            let target = session.beatIt(for: ex).target.map { BeatItText.number($0, bodyweight: ex.loadKind == .bodyweight, kind: ex.loadKind, unit: unit) }
            HStack(spacing: Theme.Spacing.s3) {
                ExerciseThumb(mediaRef: ex.mediaRef, primary: ex.primaryMuscles, side: Theme.Size.thumbLarge)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Up next").font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                    Text(ex.name).font(.headline).foregroundStyle(Theme.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Set \(number) · \(load)").font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                    if let target {
                        Text("Beat it \(target)").font(Theme.Fonts.secondary.weight(.semibold)).foregroundStyle(Theme.Colors.textPrimary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Spacing.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
            .accessibilityElement(children: .combine)
        }
    }
}

/// Big neutral rest actions on the full-screen view.
private struct RestActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
            .foregroundStyle(Theme.Colors.textPrimary)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.primaryButton)
            .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.button))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// iOS 17 to 26.0: the dock as a bottom inset on a tab's root view.
private struct RestDockInset: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if RestDock.usesAccessory {
            content
        } else {
            // QA B2 (iOS 17–25): the pill is a sibling under the tab's content, not a
            // safeAreaInset overlay, so the NavigationStack and its List end at the
            // pill's real top edge (and, with no rest, at the tab bar's). Nothing is
            // drawn under the opaque bar or the pill. The top keeps its safe area so the
            // large title still collapses.
            let dock = RestDock.shared
            VStack(spacing: 0) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                if dock.isActive, let session = dock.session {
                    RestDockBar(session: session)
                        .padding(.horizontal, Theme.Spacing.s3)
                        .padding(.vertical, Theme.Spacing.s2)
                        .background(Theme.Colors.bgCanvas)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .animation(reduceMotion ? Theme.Motion.crossfade : Theme.Motion.springBanner, value: dock.isActive)
        }
    }
}

/// iOS 26.1+: the dock as the tab bar's bottom accessory.
private struct RestDockAccessoryPlacement: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            let dock = RestDock.shared
            content.tabViewBottomAccessory(isEnabled: dock.isActive) {
                if let session = dock.session { RestDockAccessory(session: session) }
            }
        } else {
            content
        }
    }
}

extension View {
    /// Put on each tab's root view (RootView).
    func restDockInset() -> some View { modifier(RestDockInset()) }
    /// Put on the TabView (RootView).
    func restDockAccessory() -> some View { modifier(RestDockAccessoryPlacement()) }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
