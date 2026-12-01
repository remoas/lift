import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit
import LiftCore

// Lock Screen, StandBy and Dynamic Island views for the rest Live Activity
// (design/live-activity.md §3–9 and delta-live-activity-bodyweight.md).
// Ember only on the Resting ring / draining line, Skip, and Log set; tabular
// numerals; no bar.

enum RestTokens {
    static let emberDark = Color(red: 1.0, green: 0x8A / 255, blue: 0x3D / 255)        // #FF8A3D
    static let emberLight = Color(red: 0xC2 / 255, green: 0x41 / 255, blue: 0x0C / 255) // #C2410C
    static func ember(_ s: ColorScheme) -> Color { s == .dark ? emberDark : emberLight }
    /// Spec v2 `accentText`: Ember for text and glyphs. Light #A8380A is 5.6:1 on the
    /// #F4F3F1 chip (AC 157); dark #FF8A3D is 7.3:1 on #161618.
    static let accentTextLight = Color(hex: 0xA8380A)
    static func accentText(_ s: ColorScheme) -> Color { s == .dark ? emberDark : accentTextLight }
    static func raised(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x1E1E21) : .white }
    static func sunken(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x161618) : Color(hex: 0xF4F3F1) }
    static func primary(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0xF5F4F1) : Color(hex: 0x141413) }
    static func secondary(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0xA6A39E) : Color(hex: 0x5E5B57) }
    static func accentSoft(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x3A1E0E) : Color(hex: 0xFCEDE5) }
    static func track(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x2C2C30) : Color(hex: 0xE6E4E0) }
    // The Island is always dark.
    static let islandPrimary = Color(hex: 0xF5F4F1)
    static let islandSecondary = Color(hex: 0xA6A39E)
    static let islandTrack = Color(hex: 0x6E6B67)
    static let islandSunken = Color(hex: 0x2C2C30)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// What the views draw, from the content state plus the system's stale flag.
struct RestActivityModel {
    var state: RestActivityAttributes.ContentState
    var isStale: Bool

    var phase: RestActivityPhase {
        if state.phase == .ready { return .ready }
        if state.phase == .restOver || state.over || isStale { return .restOver }
        return .resting
    }
    var over: Bool { phase == .restOver }
    var isReady: Bool { phase == .ready }
    var isResting: Bool { phase == .resting }
    var interval: ClosedRange<Date> { state.start...max(state.end, state.start.addingTimeInterval(1)) }
    var beat: String? { state.beat }
}

enum RestRender {
    /// True inside the widget extension, where ActivityKit draws ProgressView(timerInterval:).
    static let inWidget = Bundle.main.bundleURL.pathExtension == "appex"
}

/// Signature 2: a 3 pt Ember line that drains left-to-right, left-anchored.
struct DrainingLine: View {
    let model: RestActivityModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isLuminanceReduced) private var aod

    var body: some View {
        Group {
            if model.over {
                Capsule().fill(RestTokens.track(scheme))
            } else {
                ProgressView(timerInterval: model.interval, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear)
                    .tint(RestTokens.ember(scheme).opacity(aod ? 0.6 : 1))
                    .labelsHidden()
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// The Island's Ember mini ring: butt caps, from 12 o'clock, draining to empty.
struct MiniRing: View {
    let model: RestActivityModel
    var size: CGFloat = 23
    var line: CGFloat = 2.5
    var tint: Color = RestTokens.emberDark
    var track: Color = RestTokens.islandTrack.opacity(0.5)

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: line)
            if !model.over {
                if RestRender.inWidget {
                    // The system draws this as a smooth stroke and drains it without updates.
                    ProgressView(timerInterval: model.interval, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular)
                        .tint(tint)
                        .labelsHidden()
                } else {
                    // In-app review renders: the same stroke, drawn (UIKit's circular
                    // ProgressView is a ticked spinner outside a widget; QA Should 2).
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let total = model.interval.upperBound.timeIntervalSince(model.interval.lowerBound)
                        let left = max(0, model.interval.upperBound.timeIntervalSince(ctx.date))
                        Circle()
                            .trim(from: 0, to: total > 0 ? left / total : 0)
                            .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                            .rotationEffect(.degrees(-90))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Square thumbs bundled in the extension (tools/make_surface_thumbs.py), keyed by mediaRef.
enum SurfaceThumbs {
    static func image(_ key: String?) -> UIImage? {
        guard let name = SurfaceMedia.thumbName(mediaRef: key) else { return nil }
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Phone") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

/// Spec v2 AC 157/158: the exercise thumbnail, or the region symbol on accentSoft.
struct ActivityThumb: View {
    let state: RestActivityAttributes.ContentState
    var side: CGFloat = 44
    var circle = false
    var dark = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s: ColorScheme = dark ? .dark : scheme
        ZStack {
            if let img = SurfaceThumbs.image(state.mediaKey) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                RestTokens.accentSoft(s)
                Image(systemName: state.symbol ?? "dumbbell.fill")
                    .font(.system(size: side * 0.42, weight: .medium))
                    .foregroundStyle(RestTokens.primary(s))
            }
        }
        .frame(width: side, height: side)
        .clipShape(circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)))
        .accessibilityHidden(true)
    }
}

/// Spec v2 AC 157: the Ember ring drains around a round thumbnail (replaces the
/// 3 pt line on the Lock Screen). Over: the empty track only.
struct ThumbRing: View {
    let model: RestActivityModel
    var thumb: CGFloat = 44
    var line: CGFloat = 3
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isLuminanceReduced) private var aod

    var body: some View {
        let gap: CGFloat = 3
        ZStack {
            MiniRing(model: model, size: thumb + 2 * (gap + line) - line, line: line,
                     tint: RestTokens.ember(scheme).opacity(aod ? 0.6 : 1),
                     track: RestTokens.track(scheme))
            ActivityThumb(state: model.state, side: thumb, circle: true)
                .opacity(aod ? 0.6 : 1)
        }
        .frame(width: thumb + 2 * (gap + line), height: thumb + 2 * (gap + line))
    }
}

/// One line; a long name ends at a word with "…", never mid-word (AC 111).
struct ExerciseName: View {
    let name: String
    var body: some View {
        let c = RestActivityText.nameCandidates(name)
        ViewThatFits(in: .horizontal) {
            ForEach(c, id: \.self) { Text($0).lineLimit(1).fixedSize() }
            // Even the first word is too wide: scale it rather than cut it.
            Text(c.last ?? name).lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityLabel(name)
    }
}

/// m:ss from the system timer (ticks without updates); 0:00 once over.
struct RestTime: View {
    let model: RestActivityModel
    var body: some View {
        Group {
            if model.over {
                Text("0:00")
            } else {
                Text(timerInterval: model.interval, countsDown: true, showsHours: false)
            }
        }
        .monospacedDigit()
        .fontDesign(.rounded)
        .lineLimit(1)
        .accessibilityLabel(model.over ? "Rest over" : "Rest remaining")
    }
}

/// One line, never cut mid-number: the first rung of the ladder that fits.
struct NextLine: View {
    let model: RestActivityModel
    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(model.state.ladder, id: \.self) { Text($0).lineLimit(1).fixedSize() }
        }
        .monospacedDigit()
    }
}

struct RestChips: View {
    var height: CGFloat = 44
    var minWidth: CGFloat = 56
    var primary: Color
    var skip: Color
    var sunken: Color

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: AddRestTimeIntent()) {
                Text("+30s").font(.body.weight(.medium)).monospacedDigit()
                    .foregroundStyle(primary)
                    .frame(minWidth: minWidth, minHeight: height)
                    .frame(maxWidth: .infinity)
                    .background(sunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("30 seconds more, this break only")
            Button(intent: SkipRestIntent()) {
                Text("Skip").font(.body.weight(.semibold))
                    .foregroundStyle(skip)
                    .frame(minWidth: minWidth, minHeight: height)
                    .frame(maxWidth: .infinity)
                    .background(sunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }
}


/// − / value / + for Rest over and Ready (AC 116).
struct RepsStepper: View {
    let reps: Int
    var height: CGFloat = 44
    var minWidth: CGFloat = 56
    /// AC 157: the Lock Screen value is 38 pt rounded.
    var valueSize: CGFloat = 28
    var primary: Color
    var sunken: Color

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: AdjustRepsIntent(delta: -1)) {
                Text("−").font(.body.weight(.medium))
                    .foregroundStyle(primary)
                    .frame(minWidth: minWidth, minHeight: height)
                    .background(sunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fewer reps")
            Text("\(reps)")
                .font(.system(size: valueSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primary)
                .frame(minWidth: 44, minHeight: height)
                .lineLimit(1)
                .accessibilityLabel("\(reps) reps")
            Button(intent: AdjustRepsIntent(delta: 1)) {
                Text("+").font(.body.weight(.medium))
                    .foregroundStyle(primary)
                    .frame(minWidth: minWidth, minHeight: height)
                    .background(sunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More reps")
        }
    }
}

struct LogSetChip: View {
    var height: CGFloat = 44
    var minWidth: CGFloat = 56
    var ember: Color
    var sunken: Color

    var body: some View {
        Button(intent: LogSetIntent()) {
            Text("Log set").font(.body.weight(.semibold))
                .foregroundStyle(ember)
                .frame(minWidth: minWidth, minHeight: height)
                .frame(maxWidth: .infinity)
                .background(sunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Log set")
    }
}

struct BeatLine: View {
    let model: RestActivityModel
    var color: Color
    var font: Font = .subheadline
    var body: some View {
        if let beat = model.beat {
            // CDO S2 (build 8): cut at a word ("Beat 7 plates…"), never "plat…".
            ViewThatFits(in: .horizontal) {
                ForEach(RestActivityText.nameCandidates(beat), id: \.self) { Text($0).lineLimit(1).fixedSize() }
                Text(RestActivityText.nameCandidates(beat).last ?? beat).lineLimit(1)
            }
            .font(font).foregroundStyle(color).monospacedDigit()
            .accessibilityLabel(beat)
        }
    }
}

/// Lock Screen (and StandBy, scaled by the system). Spec v2 AC 157: the thumbnail
/// leads (ringed while resting), a 40 pt rounded m:ss, Skip / Log set in accentText.
/// Ready keeps stepper and Log set on one row so the card stays under 160 pt.
struct RestLockScreenView: View {
    let model: RestActivityModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isLuminanceReduced) private var aod

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                if model.isReady {
                    ActivityThumb(state: model.state, side: 44).opacity(aod ? 0.6 : 1)
                } else {
                    ThumbRing(model: model)
                }
                VStack(alignment: .leading, spacing: 2) {
                    // Resting folds "Set N" into the Next line so four lines fit 160 pt.
                    if !model.isResting { lead }
                    ExerciseName(name: model.state.exercise)
                        .font(.body.weight(.semibold)).foregroundStyle(RestTokens.primary(scheme))
                    if model.isReady {
                        Text(model.state.needsWeight ? LoadText.addLoad(unit: model.state.unit, inLift: true) : model.state.readyLine)
                            .font(.subheadline).foregroundStyle(RestTokens.secondary(scheme))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                    } else if model.state.needsWeight {
                        Text(LoadText.addLoad(unit: model.state.unit, inLift: true)).font(.subheadline).foregroundStyle(RestTokens.secondary(scheme))
                    } else {
                        if model.isResting {
                            ViewThatFits(in: .horizontal) {
                                ForEach(model.state.ladder, id: \.self) { Text("Next: \($0)").lineLimit(1).fixedSize() }
                                Text(model.state.load).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .font(.subheadline).foregroundStyle(RestTokens.secondary(scheme)).monospacedDigit()
                        }
                        BeatLine(model: model, color: RestTokens.secondary(scheme))
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                if model.isResting || model.over {
                    RestTime(model: model)
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(RestTokens.primary(scheme))
                        .layoutPriority(2)
                }
            }
            if model.isResting && !aod {
                RestChips(primary: RestTokens.primary(scheme), skip: RestTokens.accentText(scheme), sunken: RestTokens.sunken(scheme))
            } else if !model.isResting && !aod && !model.state.needsWeight {
                HStack(spacing: 8) {
                    RepsStepper(reps: model.state.reps, minWidth: 44, valueSize: 38,
                                primary: RestTokens.primary(scheme), sunken: RestTokens.sunken(scheme))
                    LogSetChip(ember: RestTokens.accentText(scheme), sunken: RestTokens.sunken(scheme))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .animation(.easeInOut(duration: 0.15), value: model.phase)
    }

    @ViewBuilder private var lead: some View {
        if model.over {
            Text(RestActivityText.restOver(setNumber: model.state.setNumber))
                .font(.subheadline.weight(.semibold)).foregroundStyle(RestTokens.primary(scheme))
                .lineLimit(1)
        } else if let set = model.state.setLabel {
            Text(set)
                .font(.subheadline.weight(.semibold)).foregroundStyle(RestTokens.primary(scheme))
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    static func background(_ model: RestActivityModel, _ scheme: ColorScheme) -> Color {
        model.state.highlight ? RestTokens.accentSoft(scheme) : RestTokens.raised(scheme)
    }
}

/// Expanded Island regions (always dark).
struct RestExpandedLeading: View {
    let model: RestActivityModel
    var body: some View {
        // Spec v2 AC 158: the expanded Island leads with a 44 pt thumbnail.
        HStack(alignment: .center, spacing: 10) {
            ActivityThumb(state: model.state, side: 44, dark: true)
            text
        }
        .padding(.leading, 6)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.over {
                Text(RestActivityText.restOver(setNumber: model.state.setNumber))
                    .font(.footnote.weight(.semibold)).foregroundStyle(RestTokens.islandPrimary).lineLimit(1)
            } else if let set = model.state.setLabel {
                Text(set)
                    .font(.footnote.weight(.semibold)).foregroundStyle(RestTokens.islandPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            ExerciseName(name: model.state.exercise)
                .font(.body.weight(.semibold)).foregroundStyle(RestTokens.islandPrimary)
            BeatLine(model: model, color: RestTokens.islandSecondary, font: .footnote)
            if model.state.needsWeight {
                Text(LoadText.addLoad(unit: model.state.unit, inLift: true)).font(.footnote).foregroundStyle(RestTokens.islandSecondary)
            } else if let last = model.state.lastLine {
                Text(last).font(.footnote).foregroundStyle(RestTokens.islandSecondary).monospacedDigit().lineLimit(1)
            } else if !model.isReady {
                Group {
                    if model.over { Text(model.state.load).monospacedDigit().lineLimit(1) }
                    else { NextLine(model: model) }
                }
                .font(.footnote).foregroundStyle(RestTokens.islandSecondary)
            } else {
                Text(model.state.load).font(.footnote).foregroundStyle(RestTokens.islandSecondary).monospacedDigit().lineLimit(1)
            }
        }
    }
}

struct RestExpandedTrailing: View {
    let model: RestActivityModel
    var body: some View {
        if model.isResting {
            HStack(spacing: 8) {
                MiniRing(model: model, size: 34, line: 3)
                RestTime(model: model)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(RestTokens.islandPrimary)
                    .frame(minWidth: 64, alignment: .trailing)
            }
            .padding(.trailing, 6)
        }
    }
}

struct RestExpandedBottom: View {
    let model: RestActivityModel
    var body: some View {
        if model.isResting {
            RestChips(height: 44, minWidth: 56, primary: RestTokens.islandPrimary, skip: RestTokens.emberDark, sunken: RestTokens.islandSunken)
                .padding(.horizontal, 6)
        } else if !model.state.needsWeight {
            VStack(spacing: 8) {
                RepsStepper(reps: model.state.reps, height: 44, minWidth: 44, primary: RestTokens.islandPrimary, sunken: RestTokens.islandSunken)
                LogSetChip(height: 44, minWidth: 56, ember: RestTokens.emberDark, sunken: RestTokens.islandSunken)
            }
            .padding(.horizontal, 6)
        }
    }
}

struct RestCompactLeading: View {
    let model: RestActivityModel
    var body: some View {
        if model.isResting {
            MiniRing(model: model)
        } else if let n = model.state.setNumber {
            Text("\(n)")
                .font(.callout.weight(.semibold)).fontDesign(.rounded)
                .foregroundStyle(RestTokens.islandPrimary)
                .monospacedDigit()
        }
    }
}

struct RestCompactTrailing: View {
    let model: RestActivityModel
    var body: some View {
        if model.isResting {
            RestTime(model: model)
                .font(.callout.weight(.semibold)).fontDesign(.rounded)
                .foregroundStyle(RestTokens.islandPrimary)
                .frame(maxWidth: 52)
        } else {
            Text(model.state.compactTrailing)
                .font(.callout.weight(.semibold)).fontDesign(.rounded)
                .foregroundStyle(RestTokens.islandPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: 88)
        }
    }
}

struct RestMinimal: View {
    let model: RestActivityModel
    var size: CGFloat = 22
    var body: some View {
        if model.isResting {
            MiniRing(model: model, size: size, line: 2.5)
        } else if let n = model.state.setNumber {
            Text("\(n)")
                .font(.caption.weight(.semibold)).fontDesign(.rounded)
                .foregroundStyle(RestTokens.islandPrimary)
                .monospacedDigit()
        }
    }
}

/// Apple Watch Smart Stack (the .small activity family, watchOS 11+), replacing
/// the compact Island pair the system showed before (a ring, "Lift", 1:11).
/// Always dark. Resting: the Ember ring and a live m:ss, the name, then the next
/// set. Ready or rest over: "Set 3 of 4", the name, the load and Log set.
/// The Log set button runs LogSetIntent on the iPhone, like the Lock Screen one.
struct RestSmallView: View {
    let model: RestActivityModel
    @Environment(\.isLuminanceReduced) private var aod

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.isResting {
                HStack(alignment: .center, spacing: 6) {
                    MiniRing(model: model, size: 20, line: 2.5, tint: RestTokens.emberDark.opacity(aod ? 0.6 : 1))
                    RestTime(model: model)
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .foregroundStyle(RestTokens.islandPrimary)
                    Spacer(minLength: 0)
                }
                SmallTileName(name: model.state.exercise)
                if model.state.needsWeight {
                    Text(LoadText.addLoad(unit: model.state.unit, inLift: true)).font(.caption2).foregroundStyle(RestTokens.islandSecondary)
                } else {
                    ViewThatFits(in: .horizontal) {
                        ForEach(model.state.ladder, id: \.self) { Text("Next: \($0)").lineLimit(1).fixedSize() }
                        Text(model.state.load).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .font(.caption2).foregroundStyle(RestTokens.islandSecondary).monospacedDigit()
                }
            } else {
                HStack(spacing: 4) {
                    Text(model.over ? "Rest over" : (model.state.setLabel ?? "Next set"))
                        // CDO QA: Ember is the Log set fill; Ready's "Set 3 of 4" is primary.
                        .font(.caption2.weight(.semibold)).foregroundStyle(model.over ? RestTokens.emberDark : RestTokens.islandPrimary)
                        .monospacedDigit().lineLimit(1)
                    if model.over, let set = model.state.setLabel {
                        Text("· \(set)").font(.caption2).foregroundStyle(RestTokens.islandSecondary)
                            .monospacedDigit().lineLimit(1)
                    }
                }
                SmallTileName(name: model.state.exercise)
                HStack(spacing: 6) {
                    Text(model.state.needsWeight ? LoadText.addLoad(unit: model.state.unit, inLift: true) : model.state.load)
                        .font(.footnote.weight(.semibold)).fontDesign(.rounded)
                        .foregroundStyle(RestTokens.islandPrimary)
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    if !model.state.needsWeight && !aod {
                        Button(intent: LogSetIntent()) {
                            // A 32 pt Ember capsule inside a 44 pt target (Ben's 44 pt rule).
                            Text("Log set").font(.caption.weight(.semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 12).frame(minHeight: 32)
                                .background(RestTokens.emberDark, in: Capsule())
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Log set, \(model.state.load)")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
    }
}

/// The Smart Stack tile's name: up to two lines (CDO QA), then a word-boundary cut.
struct SmallTileName: View {
    let name: String
    /// Two footnote lines (the Smart Stack keeps the default text size).
    @ScaledMetric(relativeTo: .footnote) private var twoLines: CGFloat = 37

    var body: some View {
        // The first candidate that wraps within two lines; tails end at a word ("…").
        ViewThatFits(in: .vertical) {
            ForEach(RestActivityText.nameCandidates(name), id: \.self) {
                // CDO N3: a non-breaking hyphen keeps "One-Arm" together.
                Text($0.replacingOccurrences(of: "-", with: "\u{2011}")).fixedSize(horizontal: false, vertical: true)
            }
            Text(RestActivityText.nameCandidates(name).last ?? name).lineLimit(2)
        }
        .frame(maxHeight: twoLines, alignment: .topLeading)
        .font(.footnote.weight(.semibold)).foregroundStyle(RestTokens.islandPrimary)
        .accessibilityLabel(name)
    }
}
