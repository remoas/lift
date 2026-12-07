import SwiftUI
import SwiftData
import LiftCore

/// §3.9 History, grouped by Monday-start week.
struct HistoryView: View {
    var onGoToLog: () -> Void
    var onOpenWorkout: (Workout) -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(ToastCenter.self) private var toasts
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var finished: [Workout]
    @State private var backLogging = false
    @State private var showSettings = false

    private var weeks: [(start: Date, workouts: [Workout])] {
        let grouped = Dictionary(grouping: finished) { Week.start(of: $0.startedAt) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!.sorted { $0.startedAt > $1.startedAt }) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if finished.isEmpty {
                    // AC 154: the empty calendar with today ringed, one line, Go to Log.
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Spacing.s5) {
                            MonthCalendar(entries: [])
                            Text("Your first workout lands here.")
                                .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                            Button("Go to Log", action: onGoToLog).buttonStyle(PrimaryButtonStyle())
                        }
                        .screenMargins()
                        .padding(.top, Theme.Spacing.s2)
                    }
                    .clearsBottomChrome()
                } else {
                    List {
                        Section {
                            MonthCalendar(entries: finished.map { HistoryCalendar.Entry($0) })
                                .listRowInsets(EdgeInsets(top: Theme.Spacing.s2, leading: Theme.Spacing.s5, bottom: Theme.Spacing.s3, trailing: Theme.Spacing.s5))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Theme.Colors.bgCanvas)
                        }
                        ForEach(weeks, id: \.start) { week in
                            Section {
                                ForEach(week.workouts) { w in
                                    NavigationLink(value: w) { row(w) }
                                        .listRowBackground(Theme.Colors.bgCanvas)
                                        .swipeActions { Button("Delete", role: .destructive) { delete(w) } }
                                }
                            } header: {
                                Text(label(week.start))
                                    .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.Colors.textSecondary).textCase(nil)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    // QA S6/B2: the last row clears the tab bar and rest accessory.
                    .clearsBottomChrome()
                }
            }
            .background(Theme.Colors.bgCanvas)
            .navigationTitle("History")
            .navigationDestination(for: Workout.self) { WorkoutDetailView(workout: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape").frame(width: Theme.Size.hit, height: Theme.Size.hit)
                    }
                    .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { backLogging = true } label: { Image(systemName: "plus").frame(width: Theme.Size.hit, height: Theme.Size.hit) }
                        .accessibilityLabel("Log a past workout")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $backLogging) {
                BackLogSheet { date in
                    backLogging = false
                    onOpenWorkout(LiftStore.startBlank(at: date, backLog: true, context: context))
                }
            }
        }
    }

    /// AC 151: stacked 44 pt thumbnails, the first two exercises plus a count (never a
    /// routine name), date · minutes, and "n bests" in accentText.
    private func row(_ w: Workout) -> some View {
        let bests = LiftStore.bestSetIDs(in: w).count
        let minutes = Int(((w.endedAt ?? w.startedAt).timeIntervalSince(w.startedAt) / 60).rounded())
        let exercises = w.groups.map(\.exercise)
        return HStack(spacing: Theme.Spacing.s3) {
            StackedThumbs(exercises: Array(exercises.prefix(3)))
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.rowTitle(w)).font(.body).foregroundStyle(Theme.Colors.textPrimary).lineLimit(3)
                Text("\(w.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) · \(minutes) min")
                    .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer(minLength: 0)
            if bests > 0 {
                Text("\(bests) best\(bests == 1 ? "" : "s")").font(Theme.Fonts.secondary.weight(.semibold)).foregroundStyle(Theme.Colors.accentText)
            }
        }
        .frame(minHeight: Theme.Size.setRow)
    }

    /// "Bench Press, Overhead Press + 3 more": the first two exercises and a count.
    static func rowTitle(_ w: Workout) -> String {
        let names = w.groups.map(\.exercise.name)
        guard !names.isEmpty else { return "Workout" }
        let lead = names.prefix(2).joined(separator: ", ")
        // QA S6 nit: "+ n more" is glued together so it never ellipsizes or splits.
        return names.count > 2 ? "\(lead)\u{00A0}+\u{00A0}\(names.count - 2)\u{00A0}more" : lead
    }

    /// Old routine names stay; quick-log workouts are named by what was done.
    static func title(_ w: Workout) -> String {
        if !w.routineName.isEmpty, w.routineName != "Workout" { return w.routineName }
        let names = w.groups.map(\.exercise.name)
        guard let first = names.first else { return "Workout" }
        return names.count == 1 ? first : "\(first) + \(names.count - 1) more"
    }

    private func label(_ start: Date) -> String {
        let this = Week.start(of: Date())
        if start == this { return "This week" }
        if start == this.addingTimeInterval(-7 * 86_400) { return "Last week" }
        return "Week of \(start.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private func delete(_ w: Workout) {
        // Undo restores the same workout: deletion is deferred until the toast ends.
        let snapshot = WorkoutArchive(w)
        context.delete(w)
        _ = LiftStore.save(context)
        // Labelled: an unlabelled trailing closure binds to `onCommit` (Swift 5 backward
        // matching), which "restored" the item when the Undo window ended (Ben, 1.0 (2)).
        toasts.show("Workout deleted", undo: {
            snapshot.restore(into: context)
        })
    }
}

/// Values needed to put a deleted workout back exactly (same UUIDs).
struct WorkoutArchive {
    let id: UUID, routineID: UUID?, routineName: String, startedAt: Date, endedAt: Date?, healthKitID: String?, note: String, isBackLog: Bool
    let sets: [(LiftStore.RemovedSet, Exercise)]

    @MainActor init(_ w: Workout) {
        id = w.id; routineID = w.routineID; routineName = w.routineName; startedAt = w.startedAt; endedAt = w.endedAt
        healthKitID = w.healthKitID; note = w.note; isBackLog = w.isBackLog
        sets = w.allSets.compactMap { s in s.exercise.map { (LiftStore.RemovedSet(s), $0) } }
    }

    @MainActor func restore(into context: ModelContext) {
        let w = Workout(startedAt: startedAt)
        w.routineID = routineID; w.routineName = routineName
        w.id = id; w.endedAt = endedAt; w.healthKitID = healthKitID; w.note = note; w.isBackLog = isBackLog
        context.insert(w)
        for (r, ex) in sets {
            let s = r.makeEntry(exercise: ex)
            context.insert(s)
            s.workout = w
        }
        _ = LiftStore.save(context)
    }
}

/// Back-log: pick the date, then log as usual (no rest timer).
struct BackLogSheet: View {
    var onStart: (Date) -> Void
    @State private var date = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.compact)
            }
            .navigationTitle("Log a past workout")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Button("Start logging") { onStart(date) }
                    .buttonStyle(PrimaryButtonStyle()).screenMargins()
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

/// Workout detail: edit sets after the fact; bests recompute.
struct WorkoutDetailView: View {
    let workout: Workout
    @Environment(\.modelContext) private var context
    @State private var editing: SetEntry?

    var body: some View {
        let bests = LiftStore.bestSetIDs(in: workout)
        List {
            Section {
                Text(summary(bests: bests.count))
                    .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(workout.groups, id: \.exercise.id) { g in
                // A single-exercise workout already uses the exercise as the
                // navigation title; don't repeat it as an uppercase section header.
                Section { setRows(g.sets, bests: bests) } header: {
                    // Redesign v2 frame 14: a 40 pt thumbnail with the exercise name.
                    HStack(spacing: Theme.Spacing.s3) {
                        ExerciseThumb(mediaRef: g.exercise.mediaRef, primary: g.exercise.primaryMuscles, side: Theme.Size.thumbSmall)
                        Text(g.exercise.name).font(.headline).foregroundStyle(Theme.Colors.textPrimary)
                        if let side = g.sets.lazy.compactMap({ $0.startSideRaw.flatMap(BodySide.init(rawValue:)) }).first {
                            Text("· \(StartSide.historyLabel(side))").font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                    .textCase(nil)
                    .padding(.vertical, Theme.Spacing.s1)
                }
            }
            if !workout.note.isEmpty { Section("Note") { Text(workout.note) } }
        }
        .clearsBottomChrome()
        .navigationTitle(HistoryView.title(workout))
        .sheet(item: $editing) { s in
            SetEditorSheet(entry: s, title: s.exercise?.name ?? "", lastTime: nil, noLastText: nil) { _ = LiftStore.save(context) }
        }
    }
    /// "52 min, 15 sets across 5 lifts, 2 bests." Counted, never decorative.
    private func summary(bests: Int) -> String {
        let minutes = Int(((workout.endedAt ?? workout.startedAt).timeIntervalSince(workout.startedAt) / 60).rounded())
        let sets = workout.doneSets.filter { $0.kind != .warmup }.count
        let lifts = workout.groups.count
        var s = "\(minutes) min, \(sets) set\(sets == 1 ? "" : "s") across \(lifts) lift\(lifts == 1 ? "" : "s")"
        if bests > 0 { s += ", \(bests) best\(bests == 1 ? "" : "s")" }
        return s + "."
    }

    private func setRows(_ sets: [SetEntry], bests: Set<UUID>) -> some View {
        ForEach(Array(sets.enumerated()), id: \.element.id) { i, s in
            Button { editing = s } label: {
                HStack {
                    Text("\(i + 1)").font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textTertiary).frame(width: 24, alignment: .leading)
                    Text(LoadText.pair(weight: s.weight, unit: s.unit, reps: s.reps, kind: s.exercise?.loadKind ?? .loaded)).font(Theme.Fonts.setValue).foregroundStyle(Theme.Colors.textPrimary).monospacedDigit()
                    if s.kind != .working { Text(s.kind.label).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary) }
                    Spacer()
                    if bests.contains(s.id) { Text("Best").font(.footnote.weight(.semibold)).foregroundStyle(Theme.Colors.accentText) }
                }
                .frame(minHeight: Theme.Size.groupedRow)
            }
        }
    }
}


/// History rows (AC 140 / 151): up to three 44 pt thumbnails, overlapped, each with a
/// canvas ring so the stack reads. Decorative; the row title names the lifts.
struct StackedThumbs: View {
    let exercises: [Exercise]
    private let side = Theme.Size.thumb

    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(Array(exercises.enumerated()).reversed()), id: \.offset) { i, ex in
                ExerciseThumb(mediaRef: ex.mediaRef, primary: ex.primaryMuscles, side: side)
                    .overlay(RoundedRectangle.smooth(Theme.Radius.thumb(side)).strokeBorder(Theme.Colors.bgCanvas, lineWidth: 2))
                    .offset(x: CGFloat(i) * 14)
            }
        }
        .frame(width: side + CGFloat(max(exercises.count - 1, 0)) * 14, height: side, alignment: .leading)
        .accessibilityHidden(true)
    }
}
