import SwiftUI
import SwiftData
import Charts
import UIKit
import LiftCore

/// Exercise detail (redesign v2, AC 152 / 153): a full-bleed 4:3 hero when the
/// exercise has cleared media, otherwise a compact typographic header; Estimated max
/// at 44 pt with a change chip, the Ember area chart, Add to today, then Bests,
/// Note, History and this exercise's settings on cards.
struct ExerciseDetailView: View {
    @Bindable var exercise: Exercise
    @Environment(AppSettings.self) private var settings
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(filter: #Predicate<Workout> { $0.endedAt == nil && $0.isBackLog == false }, sort: \Workout.startedAt, order: .reverse)
    private var openWorkouts: [Workout]
    @State private var range: ChartRange = .threeMonths
    @State private var selected: Date?
    /// Chart draw-on, left to right (§4); 1 at once under Reduce Motion.
    @State private var reveal: CGFloat = 0
    @State private var showingEquipment = false
    @ScaledMetric(relativeTo: .largeTitle) private var maxSize: CGFloat = 44

    init(exercise: Exercise) {
        self.exercise = exercise
    }

    private var media: ExerciseMedia? {
        #if DEBUG
        if Fixtures.mediaMode == .hidden { return nil }
        #endif
        return exercise.mediaRef.flatMap(ExerciseMedia.init(key:))
    }

    /// The hero uses the same rule as thumbnails: stills, CC0 clips, and credited
    /// Grok clips while `MediaPolicy.showGrokImagery` is on.
    private var heroMedia: ExerciseMedia? { media.flatMap { $0.isLicensedImagery ? $0 : nil } }

    /// iOS 26's glass back button reads over the photo; earlier systems get a material circle.
    private var usesMaterialBack: Bool {
        guard heroMedia != nil else { return false }
        if #available(iOS 26, *) { return false }
        return true
    }

    private var rangePicker: some View {
        Picker("Range", selection: $range) {
            ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .id("exercise-detail-range")
    }

    enum ChartRange: String, CaseIterable, Identifiable {
        case month = "1M", threeMonths = "3M", year = "1Y", all = "All"
        var id: String { rawValue }
        var days: Double? {
            switch self { case .month: return 31; case .threeMonths: return 92; case .year: return 366; case .all: return nil }
        }
    }

    private var unit: WeightUnit { exercise.unit(global: settings.unit) }
    private var showingPlates: Bool { unit.isPlates }
    private var logged: [LoggedSet] { LiftStore.history(for: exercise).compactMap(\.logged) }
    private var modeLogged: [LoggedSet] { logged.filter { $0.snapshot.unit.isPlates == showingPlates } }
    private struct ChartPoint {
        var workoutID: UUID
        var date: Date
        var y: Double
        var set: SetSnapshot
    }
    private var sessions: [ChartPoint] {
        let all: [ChartPoint]
        if showingPlates {
            all = History.platesSeries(for: exercise.id, in: logged).map {
                ChartPoint(workoutID: $0.workoutID, date: $0.date, y: $0.plates, set: $0.set)
            }
        } else {
            all = History.e1RMSeries(for: exercise.id, in: logged).map {
                ChartPoint(workoutID: $0.workoutID, date: $0.date, y: value($0.e1RMKg), set: $0.set)
            }
        }
        guard let days = range.days else { return all }
        let cutoff = Date().addingTimeInterval(-days * 86_400)
        return all.filter { $0.date >= cutoff }
    }
    private var workoutCount: Int { Set(logged.map(\.snapshot.workoutID)).count }
    private var modeWorkoutCount: Int { Set(modeLogged.map(\.snapshot.workoutID)).count }
    private var today: Workout? { openWorkouts.first }
    private var inToday: Bool { today?.allSets.contains { $0.exercise === exercise } ?? false }
    private var chartFill: Color { Theme.Colors.accent.opacity(scheme == .dark ? 0.16 : 0.12) }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let heroMedia {
                    ExerciseHero(media: heroMedia)
                    VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                        Text(exercise.name).font(Theme.Fonts.display).foregroundStyle(Theme.Colors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(ExerciseHeaderText.detail(exercise)).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                    }
                    .screenMargins()
                    .padding(.top, Theme.Spacing.s5)
                } else {
                    CompactExerciseHeader(exercise: exercise)
                        .screenMargins()
                        .padding(.top, Theme.Spacing.s2)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.s6) {
                    summary
                    if modeWorkoutCount > 0, exercise.loadKind == .loaded {
                        // Bodyweight / assisted lifts have no meaningful 0 lb e1RM (AC 119).
                        VStack(spacing: Theme.Spacing.s3) {
                            chart
                            rangePicker
                        }
                    }
                    if !inToday {
                        Button("Add to today", action: addToToday).buttonStyle(PrimaryButtonStyle())
                    }
                    card("Bests") {
                        if modeWorkoutCount < 2 {
                            Text("Bests appear after your second session, so day one never counts as a fake record.")
                                .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, Theme.Spacing.s3)
                        } else {
                            bests
                        }
                    }
                    card("Note") {
                        TextField("A cue for next time", text: $exercise.note, axis: .vertical)
                            .onSubmit { _ = LiftStore.save(context) }
                            .frame(minHeight: Theme.Size.hit)
                    }
                    if !logged.isEmpty { card("History") { history }.id("exercise-detail-history") }
                    card("Settings for this exercise") { settingsRows }
                }
                .screenMargins()
                .padding(.top, Theme.Spacing.s5)
                .padding(.bottom, Theme.Spacing.s6)
            }
        }
        .ignoresSafeArea(edges: heroMedia != nil ? .top : [])
        // iOS 26 draws a scroll-edge effect under the navigation bar. With the
        // hero full-bleed, that multiplies the top sunken band (about 0.74 in
        // light) and fades into the still, with a hard line through the island.
        // Hidden only while this screen is showing a hero; other screens keep it.
        .liftHeroScrollEdgeHidden(heroMedia != nil)
        .task { await MediaStore.prefetch(exercises: [exercise]) }
        .background(Theme.Colors.bgCanvas)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(heroMedia != nil ? .hidden : .automatic, for: .navigationBar)
        .navigationBarBackButtonHidden(usesMaterialBack)
        .toolbar {
            if usesMaterialBack {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial, in: Circle())
                            .frame(width: Theme.Size.hit, height: Theme.Size.hit)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                }
            }
        }
        // A view-level .tint does not recolor the system back link — the
        // bar inherits the app accent from LiftApp. Set the bar tint while
        // this screen is visible; Ember stays on the chart.
        .background {
            NavigationBarTint(
                color: UIColor(named: "textPrimary") ?? .label,
                restore: UIColor(named: "accent") ?? .systemOrange
            )
        }
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            LiftStore.normalizeLoadMode(exercise)
            if reduceMotion { reveal = 1 } else { withAnimation(.easeOut(duration: 0.8).speed(Theme.Motion.slowFactor)) { reveal = 1 } }
        }
        .onDisappear { _ = LiftStore.save(context) }
        .sheet(isPresented: $showingEquipment) {
            EquipmentSheet(exercise: exercise, workout: today)
        }
        #if DEBUG
        .onAppear {
            if Fixtures.requested == "08c-exercise-bench-range" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    proxy.scrollTo("exercise-detail-range", anchor: .bottom)
                }
            }
            if Fixtures.requested == "ss04-start-side-history" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    proxy.scrollTo("exercise-detail-history", anchor: .center)
                }
            }
            if Fixtures.requested == "24a-media-video-scrolled" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    proxy.scrollTo("exercise-detail-settings-end", anchor: .bottom)
                }
            }
        }
        #endif
        }
    }

    // MARK: Cards

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
            Text(title).sectionLabel()
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(.horizontal, Theme.Spacing.s4)
                .padding(.vertical, Theme.Spacing.s1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface()
        }
    }

    // MARK: Add to today

    /// AC 153: a store-level add with an Undo toast. Today's open log is the Log
    /// tab's; when it's on screen, its session adds (so rest and the dock agree).
    private func addToToday() {
        let w = today ?? LiftStore.openLog(context).open
        if let session = RestDock.shared.session, session.workout === w {
            session.addExercise(exercise)
        } else {
            LiftStore.addExercise(exercise, to: w, globalUnit: settings.unit, restDefault: settings.workingRestSeconds, context: context, settingsBar: settings.plates(for: exercise.unit(global: settings.unit)).bar)
        }
        Haptics.step()
        let ex = exercise
        toasts.show("\(ex.name) added to today", undo: {
            _ = LiftStore.remove(ex, from: w, context: context)
        })
    }

    // MARK: Summary

    /// Estimated max at 44 pt with its change chip; Heaviest for bodyweight and
    /// assisted lifts (AC 116); "Not logged yet" with the reason.
    @ViewBuilder private var summary: some View {
        let kind = exercise.loadKind
        if modeWorkoutCount == 0 {
            VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                Text("Not logged yet").font(.title3.weight(.semibold)).foregroundStyle(Theme.Colors.textPrimary)
                Text(showingPlates
                     ? "Log a set and your plate counts start here."
                     : kind == .loaded
                     ? "Log a set and your estimated max starts here, worked out from the weight and reps."
                     : "Log a set and your best sets start here.")
                    .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if showingPlates, let top = heaviest {
            VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                Text("Heaviest").sectionLabel()
                // CDO M1 (build 8): at AX sizes the chip must never squeeze the
                // load out. Side by side when both fit, else value, then chip.
                let value = Text(LoadText.pair(weight: top.weight, unit: top.unit, reps: top.reps, kind: kind))
                    .font(.system(size: min(maxSize * 0.75, 48), weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s2) {
                        value.lineLimit(1).fixedSize()
                        Spacer(minLength: Theme.Spacing.s2)
                        changeChip.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                        value.lineLimit(2).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
                        changeChip
                    }
                }
                if modeWorkoutCount == 1 {
                    Text("You've logged this once. Next time, you'll have a number to beat.")
                        .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if kind == .loaded, let latest = sessions.last {
            VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                Text("Estimated max").sectionLabel()
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s2) {
                    Text(UnitMath.format(latest.y.rounded()))
                        .font(Theme.Fonts.numeralHero(min(maxSize, 64)))
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(unit.symbol).font(.title3.weight(.medium)).foregroundStyle(Theme.Colors.textSecondary)
                    Spacer(minLength: Theme.Spacing.s2)
                    changeChip
                }
                .accessibilityElement(children: .combine)
                if modeWorkoutCount == 1 {
                    Text("You've logged this once. Next time, you'll have a number to beat.")
                        .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if let top = heaviest {
            VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                Text("Heaviest").sectionLabel()
                Text(LoadText.pair(weight: top.weight, unit: top.unit, reps: top.reps, kind: kind))
                    .font(.system(size: min(maxSize * 0.75, 48), weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text("Logged \(modeWorkoutCount) time\(modeWorkoutCount == 1 ? "" : "s").")
                    .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }

    private var heaviest: SetSnapshot? {
        let working = modeLogged.filter { $0.snapshot.kind.countsForRecords }.map(\.snapshot)
        if showingPlates {
            return working.max(by: { $0.weight < $1.weight })
        }
        return exercise.loadKind == .assisted
            ? working.min(by: { $0.weightKg < $1.weightKg })
            : working.max(by: { $0.weightKg < $1.weightKg })
    }

    /// "↗ 23 lb since Sep" in accentText only when it went up. A drop or a hold is
    /// textSecondary with no arrow (scope §3.4.2); the 3-session hold keeps its words.
    @ViewBuilder private var changeChip: some View {
        if let c = change {
            HStack(spacing: Theme.Spacing.s1) {
                if c.up { Image(systemName: "arrow.up.right").font(.caption.weight(.bold)) }
                Text(c.text).font(.footnote.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(c.up ? Theme.Colors.accentText : Theme.Colors.textSecondary)
            .padding(.horizontal, Theme.Spacing.s3)
            .frame(minHeight: 28)
            .background(Theme.Colors.bgSunken, in: Capsule())
            .fixedSize()
            .accessibilityLabel(c.up ? "Up \(c.text)" : c.text)
        }
    }

    private var change: (text: String, up: Bool)? {
        if showingPlates {
            let all = History.platesSeries(for: exercise.id, in: logged)
            let recent = all.suffix(3).map(\.plates)
            if all.count >= 3, ((recent.max() ?? 0) - (recent.min() ?? 0)) < 0.5 {
                return ("Holding for 3 sessions", false)
            }
        } else {
            let all = History.e1RMSeries(for: exercise.id, in: logged)
            let recent = all.suffix(3).map(\.e1RMKg)
            if all.count >= 3, ((recent.max() ?? 0) - (recent.min() ?? 0)) < 0.5 {
                return ("Holding for 3 sessions", false)
            }
        }
        guard let latest = sessions.last, let first = sessions.first, first.workoutID != latest.workoutID else { return nil }
        let delta = Int((latest.y - first.y).rounded())
        let since = first.date.formatted(.dateTime.month(.abbreviated))
        let unitWord = showingPlates ? WeightUnit.plates.symbol(for: Double(abs(delta))) : unit.symbol
        if delta > 0 { return ("\(delta) \(unitWord) since \(since)", true) }
        if delta < 0 { return ("\u{2212}\(abs(delta)) \(unitWord) since \(since)", false) }
        return ("Level since \(since)", false)
    }

    // MARK: Chart

    private var chart: some View {
        let points = sessions
        let selectedPoint = selected.flatMap { d in points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        let domain = yDomain(points.map(\.y))
        return Chart {
            // AC 152: Ember line over a flat chartFill, with points; the latest gets a halo.
            ForEach(points, id: \.workoutID) { p in
                AreaMark(x: .value("Date", p.date), yStart: .value("Base", domain.lowerBound), yEnd: .value("Load", p.y))
                    .foregroundStyle(chartFill)
                    .interpolationMethod(.monotone)
            }
            ForEach(points, id: \.workoutID) { p in
                LineMark(x: .value("Date", p.date), y: .value("Load", p.y))
                    .foregroundStyle(Theme.Colors.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                PointMark(x: .value("Date", p.date), y: .value("Load", p.y))
                    .foregroundStyle(Theme.Colors.accent).symbolSize(24)
            }
            if let last = points.last {
                PointMark(x: .value("Date", last.date), y: .value("Load", last.y))
                    .foregroundStyle(Theme.Colors.accent.opacity(0.18)).symbolSize(320)
                PointMark(x: .value("Date", last.date), y: .value("Load", last.y))
                    .foregroundStyle(Theme.Colors.accent).symbolSize(70)
            }
            if let first = points.first, points.count > 1 {
                PointMark(x: .value("Date", first.date), y: .value("Load", first.y))
                    .opacity(0)
                    .annotation(position: .top, alignment: .leading) {
                        Text(UnitMath.format(first.y.rounded())).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textTertiary)
                    }
            }
            if let s = selectedPoint {
                RuleMark(x: .value("Date", s.date))
                    .foregroundStyle(Theme.Colors.separator)
                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                        Text("\(s.date.formatted(.dateTime.day().month(.abbreviated))) · \(chartAnnotation(s))")
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .padding(Theme.Spacing.s1)
                            .background(Theme.Colors.bgRaised, in: .continuous(Theme.Radius.control))
                    }
            }
        }
        .chartYAxis(.hidden)
        // Tight y range: the line fills the plot, no big empty gap (QA 14).
        .chartYScale(domain: domain)
        .chartXScale(domain: (points.first?.date ?? Date())...max(Date(), points.last?.date ?? Date()))
        .chartXAxis {
            // Start month on the left, "Today" on the right.
            AxisMarks(values: [points.first?.date, Date()].compactMap { $0 }) { v in
                AxisValueLabel(anchor: (v.index == 0) ? .topLeading : .topTrailing) {
                    if let d = v.as(Date.self) {
                        Text(v.index == 0 ? d.formatted(.dateTime.month(.abbreviated)) : "Today")
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.Colors.textTertiary)
                    }
                }
            }
        }
        .chartXSelection(value: $selected)
        .sensoryFeedback(.selection, trigger: selectedPoint?.workoutID)
        .frame(height: 180)
        // Draw-on: the plot is revealed left to right on first appearance.
        .mask(alignment: .leading) {
            GeometryReader { g in Rectangle().frame(width: g.size.width * reveal) }
        }
        .accessibilityLabel(showingPlates ? "Plates over time" : "Estimated max over time")
    }

    private func yDomain(_ values: [Double]) -> ClosedRange<Double> {
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.15, 2.5)
        return (lo - pad)...(hi + pad)
    }

    private func value(_ kg: Double) -> Double { UnitMath.convert(kg, from: .kg, to: unit) }
    private func weight(_ kg: Double) -> String { "\(UnitMath.format(value(kg).rounded())) \(unit.symbol)" }
    private func chartAnnotation(_ s: ChartPoint) -> String {
        if showingPlates {
            return LoadText.pair(s.set)
        }
        return "\(weight(s.set.e1RMKg ?? 0)) from \(WeightText.pair(s.set, in: unit, step: unit.defaultStep / 2, kind: exercise.loadKind))"
    }

    // MARK: Bests

    @ViewBuilder private var bests: some View {
        let kind = exercise.loadKind
        let working = modeLogged.filter { $0.snapshot.kind.countsForRecords }.map(\.snapshot)
        let heaviest = showingPlates
            ? working.max(by: { $0.weight < $1.weight })
            : kind == .assisted
            ? working.min(by: { $0.weightKg < $1.weightKg })
            : working.max(by: { $0.weightKg < $1.weightKg })
        if let heaviest {
            bestRow("Heaviest", LoadText.pair(weight: heaviest.weight, unit: heaviest.unit, reps: heaviest.reps, kind: kind), heaviest.date)
        }
        if !showingPlates, kind == .loaded, let e = working.filter({ $0.e1RMKg != nil }).max(by: { $0.e1RMKg! < $1.e1RMKg! }) {
            bestRow("Estimated max", weight(e.e1RMKg!), e.date)
        }
        if let top = heaviest {
            let atTop = showingPlates
                ? working.filter { abs($0.weight - top.weight) < 0.5 }
                : working.filter { abs($0.weightKg - top.weightKg) <= PRDetector.toleranceKg }
            if let most = atTop.max(by: { $0.reps < $1.reps }) {
                let label = showingPlates
                    ? "Most reps at \(LoadText.plates(top.weight))"
                    : kind == .loaded ? "Most reps at \(UnitMath.format(top.weight))" : "Most reps at \(LoadText.pair(weight: top.weight, unit: top.unit, reps: top.reps, kind: kind).replacingOccurrences(of: " × \(top.reps)", with: ""))"
                bestRow(label, "\(most.reps)", most.date)
            }
        }
        if showingPlates, let v = working.max(by: { $0.plateVolume < $1.plateVolume }) {
            bestRow("Biggest set", "\(Int(v.plateVolume.rounded()).formatted()) plates", v.date)
        } else if !showingPlates, kind == .loaded, let v = working.max(by: { $0.volumeKg < $1.volumeKg }) {
            bestRow("Biggest set", "\(Int(value(v.volumeKg).rounded()).formatted()) \(unit.symbol)", v.date)
        }
    }

    private func bestRow(_ label: String, _ value: String, _ date: Date) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.Colors.textPrimary)
            Spacer()
            Text(value).font(Theme.Fonts.bodyNumber).foregroundStyle(Theme.Colors.textPrimary)
            Text(Calendar.current.isDateInToday(date) ? "Today" : date.formatted(.dateTime.day().month(.abbreviated)))
                .font(Theme.Fonts.bodyNumber).foregroundStyle(Theme.Colors.textSecondary)
                .frame(minWidth: 64, alignment: .trailing)
        }
        .frame(minHeight: Theme.Size.groupedRow)
    }

    // MARK: History

    private var history: some View {
        let byWorkout = Dictionary(grouping: LiftStore.history(for: exercise)) { $0.workout?.id }
        let workouts = byWorkout.values.compactMap(\.first?.workout).sorted { $0.startedAt > $1.startedAt }.prefix(10)
        return ForEach(Array(workouts), id: \.id) { w in
            let sets = (byWorkout[w.id] ?? []).sorted { $0.order < $1.order }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.s2) {
                    Text(w.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.body).foregroundStyle(Theme.Colors.textPrimary)
                    if let side = sets.lazy.compactMap({ $0.startSideRaw.flatMap(BodySide.init(rawValue:)) }).first {
                        Text(StartSide.historyLabel(side)).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                            .accessibilityLabel("\(side.title) first")
                    }
                }
                Text(sets.map { LoadText.pair(weight: $0.weight, unit: $0.unit, reps: $0.reps, kind: exercise.loadKind, style: exercise.loadKind == .loaded ? .tightest : .full) }.joined(separator: ", "))
                    .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
            }
            .frame(minHeight: Theme.Size.groupedRow, alignment: .leading)
        }
    }

    // MARK: Settings

    /// "Pin-stack machine · One arm" / "Plate-loaded machine · Two points".
    private var equipmentSummary: String {
        var parts = [exercise.equipment.setupLabel]
        if exercise.equipment.isPlateMachine { parts.append(LoadPointsText.title(exercise.loadPoints)) }
        if exercise.oneArmAtATime { parts.append("One arm") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var settingsRows: some View {
        Button { showingEquipment = true } label: {
            HStack(spacing: Theme.Spacing.s3) {
                Text("Equipment").foregroundStyle(Theme.Colors.textPrimary)
                Spacer(minLength: Theme.Spacing.s3)
                Text(equipmentSummary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: Theme.Size.hit)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Equipment, \(exercise.equipment.setupLabel)")
        Stepper("Rep goal \(exercise.repGoal)", value: $exercise.repGoal, in: 3...30).monospacedDigit().frame(minHeight: Theme.Size.hit)
        Stepper(value: Binding(get: { exercise.restSec ?? settings.workingRestSeconds }, set: { exercise.restSec = $0 }), in: 15...600, step: 15) {
            Text("Rest \(RestCountdown.format(TimeInterval(exercise.restSec ?? settings.workingRestSeconds)))").monospacedDigit()
        }
        .frame(minHeight: Theme.Size.hit)
        if exercise.equipment.allowsStackPlates {
            // Enum tags, not Bool: iOS 17 and 18 check both Weight and Plates
            // when the tags are false/true, and a plates unit-override then
            // leaves lb/kg on screen under a Plates checkmark.
            Picker("Load", selection: Binding(get: { showingPlates ? StackLoadMode.plates : StackLoadMode.weight }, set: { mode in
                LiftStore.setLogAsPlates(exercise, mode.isPlates, in: today, globalUnit: settings.unit, settingsBar: settings.plates(for: settings.unit).bar)
            })) {
                Text(StackLoadMode.weight.title).tag(StackLoadMode.weight)
                Text(StackLoadMode.plates.title).tag(StackLoadMode.plates)
            }
            .id(showingPlates)
            .frame(minHeight: Theme.Size.hit)
        }
        if !showingPlates {
            Stepper(value: Binding(get: { exercise.step(for: unit) }, set: { exercise.plateStep = $0 }), in: 0.5...20, step: unit == .kg ? 1.25 : 2.5) {
                Text("Plate step \(UnitMath.format(exercise.step(for: unit))) \(unit.symbol)").monospacedDigit()
            }
            .frame(minHeight: Theme.Size.hit)
            if exercise.equipment.usesPlates {
                let bar = exercise.resolvedBar(for: unit, settingsBar: settings.plates(for: unit).bar)
                Picker("Bar", selection: Binding(get: { bar }, set: { exercise.barWeight = $0; exercise.barUnit = unit })) {
                    ForEach(BarWeight.options(for: exercise.equipment, unit: unit, including: bar), id: \.self) { w in
                        Text("\(UnitMath.format(w)) \(unit.symbol)").monospacedDigit().tag(w)
                    }
                }
                .frame(minHeight: Theme.Size.hit)
            }
            Picker("Unit", selection: Binding(get: { exercise.unitOverride?.isMass == true ? exercise.unitOverride : nil }, set: { exercise.unitOverride = $0; exercise.plateStep = nil })) {
                Text("Use default (\(settings.unit.symbol))").tag(WeightUnit?.none)
                ForEach(WeightUnit.massUnits) { Text($0.symbol).tag(WeightUnit?.some($0)) }
            }
        }
        Color.clear.frame(height: 0).id("exercise-detail-settings-end")
    }
}

private extension View {
    @ViewBuilder
    func liftHeroScrollEdgeHidden(_ hidden: Bool) -> some View {
        if hidden {
            if #available(iOS 26.0, *) {
                self.scrollEdgeEffectHidden(true, for: .top)
            } else {
                self
            }
        } else {
            self
        }
    }
}

/// Recolors the system back link on this screen only, then restores the app accent.
/// A SwiftUI `.tint` on the destination does not reach the bar, so this walks
/// up to the `UINavigationBar` in the host window.
private struct NavigationBarTint: UIViewRepresentable {
    var color: UIColor
    var restore: UIColor

    func makeCoordinator() -> Coordinator { Coordinator(restore: restore) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.restore = restore
        let apply: () -> Void = { _ = view.liftNavigationBar().map { $0.tintColor = color } }
        DispatchQueue.main.async(execute: apply)
        // List scrolling can reset the system bar to the app accent
        // (the 24a scrolled fixture showed Friday in Ember after scrollTo).
        // Re-apply after the next layouts; screenshots wait 2.5s.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: apply)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: apply)
    }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        view.liftNavigationBar()?.tintColor = coordinator.restore
    }

    final class Coordinator {
        var restore: UIColor
        init(restore: UIColor) { self.restore = restore }
    }
}

private extension UIView {
    func liftNavigationBar() -> UINavigationBar? {
        var current: UIView? = self
        while let view = current {
            if let bar = view as? UINavigationBar { return bar }
            if let nav = view.next as? UINavigationController { return nav.navigationBar }
            current = view.superview
        }
        return window?.liftDescendantNavigationBar()
    }

    func liftDescendantNavigationBar() -> UINavigationBar? {
        if let bar = self as? UINavigationBar { return bar }
        for sub in subviews {
            if let bar = sub.liftDescendantNavigationBar() { return bar }
        }
        return nil
    }
}
