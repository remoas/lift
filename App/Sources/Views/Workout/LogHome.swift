import SwiftUI
import SwiftData
import LiftCore

/// Log, nothing in progress (redesign v2 AC 143, frame 01): the date, a week strip
/// once there is history, today's logged exercises when a workout is already finished,
/// otherwise one line about the last session, **Add exercise** (the only Ember fill)
/// and up to four recent lifts. A trained day opens that workout. No routine names or "Next up".
struct LogHome: View {
    let session: WorkoutSession
    var onAdd: () -> Void
    var onOpenWorkout: (Workout) -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(CloudSyncMonitor.self) private var cloud
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var finished: [Workout]
    /// More than one finished workout on a tapped day.
    @State private var choosing: DayWorkouts?
    /// Shown once, on the first open after a week that came in under the goal.
    @State private var quietLine: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s5) {
            Text(Date().formatted(.dateTime.day().month(.wide)))
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.Colors.textSecondary)
                .padding(.top, -Theme.Spacing.s3)
            // Squint QA (6 Dec): hide the week strip and "No days trained this week"
            // when there is no history. Once anything has been logged, the strip stays.
            if !finished.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                    WeekStrip(entries: weekEntries, onSelectDay: { openDay($0) })
                    Text(WeekConsistency.line(trainedDays: trainedThisWeek))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textSecondary)
                    if let quietLine {
                        Text(quietLine)
                            .font(.body.monospacedDigit())
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if cloud.isRestoring {
                restoringCard
            } else if cloud.restoreFailed {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Couldn't reach iCloud. Your workouts will come over when you're back online.")
                        .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                    Button("Try again") { cloud.retry() }.buttonStyle(TextActionStyle())
                }
            }
            if todayWorkouts.isEmpty {
                // Squint fix L1: something real to look at in the first second (decorative clip).
                LogHeroView(media: AmbientHero.media(recentMediaRefs: heroRefs))
            }
            if !todayWorkouts.isEmpty {
                todaySection
            } else if let last = finished.first {
                let minutes = Int(((last.endedAt ?? last.startedAt).timeIntervalSince(last.startedAt) / 60).rounded())
                Text(HistoryCalendar.lastSession(last.startedAt, minutes: minutes))
                    .font(.body).foregroundStyle(Theme.Colors.textSecondary)
            } else {
                Text("Log what you lift. Lift remembers it for next time.")
                    .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Add exercise", action: onAdd).buttonStyle(PrimaryButtonStyle())
            if !recents.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                    Text("Pick up where you left off").sectionLabel()
                    VStack(spacing: 0) {
                        ForEach(Array(recents.enumerated()), id: \.element.id) { i, ex in
                            if i > 0 { Divider().overlay(Theme.Colors.separator).padding(.leading, Theme.Size.thumbLarge + Theme.Spacing.s3) }
                            recentRow(ex)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.s4)
                    .padding(.vertical, Theme.Spacing.s1)
                    .cardSurface()
                }
            }
        }
        .padding(.top, Theme.Spacing.s3)
        .task { await MediaStore.prefetch(exercises: recents) }
        .onAppear { noteQuietWeek() }
        .onChange(of: finished.count) { _, _ in noteQuietWeek() }
        .sheet(item: $choosing) { day in
            DayWorkoutsSheet(day: day)
        }
    }

    /// Media of the lifts in the latest finished workouts, newest first (the hero's pick).
    private var heroRefs: [String?] {
        finished.prefix(12).flatMap { w in w.groups.map { $0.exercise.mediaRef } }
    }

    private var trainedThisWeek: Int {
        WeekConsistency.trainedDayCount(starts: finished.map(\.startedAt))
    }

    /// One gentle line after a lighter week. Stored so the next open this week stays quiet.
    private func noteQuietWeek() {
        let now = Date()
        let week = Week.start(of: now)
        if let shown = settings.quietWeekNoteStart, HistoryCalendar.isSameDay(shown, as: week) { return }
        guard let line = WeekConsistency.quietWeekLine(starts: finished.map(\.startedAt), now: now, goal: settings.weeklyGoal) else { return }
        quietLine = line
        settings.quietWeekNoteStart = week
    }

    /// Finished workouts that started on the local calendar day of `now`.
    private var todayWorkouts: [Workout] {
        let now = Date()
        return finished
            .filter { HistoryCalendar.isSameDay($0.startedAt, as: now) && !$0.groups.isEmpty }
            .sorted { $0.startedAt < $1.startedAt }
    }

    /// This week's finished workouts, including one back-logged onto an earlier day.
    private var weekEntries: [HistoryCalendar.Entry] {
        let now = Date()
        guard let start = HistoryCalendar.week(containing: now).first else { return [] }
        let end = Calendar.current.date(byAdding: .day, value: 7, to: start) ?? start
        return finished
            .filter { $0.startedAt >= start && $0.startedAt < end }
            .map { HistoryCalendar.Entry($0) }
    }

    private func openDay(_ day: Date) {
        let matches = finished
            .filter { HistoryCalendar.isSameDay($0.startedAt, as: day) }
            .sorted { $0.startedAt < $1.startedAt }
        if matches.count == 1, let only = matches.first {
            onOpenWorkout(only)
        } else if !matches.isEmpty {
            choosing = DayWorkouts(date: day, workouts: matches)
        }
    }

    private var todaySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
            Text("Today").sectionLabel()
            VStack(spacing: Theme.Spacing.s3) {
                ForEach(todayWorkouts) { w in
                    Button { onOpenWorkout(w) } label: { todayCard(w) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows this workout")
                }
            }
        }
    }

    private func todayCard(_ w: Workout) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s3) {
            HStack(alignment: .firstTextBaseline) {
                Text(todayCaption(w))
                    .font(Theme.Fonts.secondary)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer(minLength: Theme.Spacing.s2)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .accessibilityHidden(true)
            }
            ForEach(Array(w.groups.enumerated()), id: \.offset) { index, g in
                if index > 0 { Divider().overlay(Theme.Colors.separator) }
                exerciseBlock(g)
            }
        }
        .padding(Theme.Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    private func exerciseBlock(_ g: (exercise: Exercise, sets: [SetEntry])) -> some View {
        let done = g.sets.filter(\.isDone)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
            HStack(alignment: .center, spacing: Theme.Spacing.s3) {
                ExerciseThumb(mediaRef: g.exercise.mediaRef, primary: g.exercise.primaryMuscles, side: Theme.Size.thumbSmall)
                Text(g.exercise.name)
                    .font(.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if !done.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(done, id: \.id) { s in
                        Text(setLine(s))
                            .font(Theme.Fonts.secondary)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.leading, Theme.Size.thumbSmall + Theme.Spacing.s3)
            }
        }
    }

    private func setLine(_ s: SetEntry) -> String {
        let pair = LoadText.pair(weight: s.weight, unit: s.unit, reps: s.reps, kind: s.exercise?.loadKind ?? .loaded)
        guard s.kind != .working else { return pair }
        return "\(pair) · \(s.kind.label)"
    }

    private func todayCaption(_ w: Workout) -> String {
        let minutes = max(0, Int(((w.endedAt ?? w.startedAt).timeIntervalSince(w.startedAt) / 60).rounded()))
        let sets = w.doneSets.filter { $0.kind != .warmup }.count
        return "\(minutes) min · \(sets) set\(sets == 1 ? "" : "s")"
    }

    /// AC 155: no sync total (CloudKit never reports one), only a locally known count.
    private var restoringCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
            Text("Bringing your workouts over from iCloud")
                .font(.headline).foregroundStyle(Theme.Colors.textPrimary)
            IndeterminateLine()
            Text(finished.isEmpty
                 ? "You can log now; anything you log is kept."
                 : "\(finished.count) workout\(finished.count == 1 ? "" : "s") so far. More may still be arriving.")
                .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    /// Up to four lifts from the latest finished workouts, newest first, no repeats.
    private var recents: [Exercise] {
        var seen = Set<UUID>()
        var out: [Exercise] = []
        for w in finished.prefix(12) {
            for g in w.groups where !seen.contains(g.exercise.id) {
                seen.insert(g.exercise.id)
                out.append(g.exercise)
                if out.count == 4 { return out }
            }
        }
        return out
    }

    private func recentRow(_ ex: Exercise) -> some View {
        let unit = ex.unit(global: settings.unit)
        let beat = LiftStore.beatIt(for: ex, excluding: session.workout, unit: unit)
        let target = beat.target.map { BeatItText.number($0, bodyweight: ex.loadKind == .bodyweight, kind: ex.loadKind, unit: unit) }
        return HStack(spacing: Theme.Spacing.s3) {
            ExerciseThumb(mediaRef: ex.mediaRef, primary: ex.primaryMuscles, side: Theme.Size.thumbLarge)
            VStack(alignment: .leading, spacing: 2) {
                Text(ex.name).font(.body).foregroundStyle(Theme.Colors.textPrimary).lineLimit(2)
                if let target {
                    Text("Beat \(target)").font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            Spacer(minLength: Theme.Spacing.s2)
            Button {
                Haptics.step()
                session.addExercise(ex)
            } label: {
                Image(systemName: "plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .frame(width: Theme.Size.hit, height: Theme.Size.hit)
                    .background(Theme.Colors.bgSunken, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add \(ex.name) to today")
        }
        .padding(.vertical, Theme.Spacing.s2)
    }
}

/// Two or more finished workouts on one day, so a tap has to choose.
private struct DayWorkouts: Identifiable {
    let date: Date
    let workouts: [Workout]
    var id: Date { Calendar.current.startOfDay(for: date) }
}

/// Pick one workout, then the same detail History pushes.
private struct DayWorkoutsSheet: View {
    let day: DayWorkouts

    var body: some View {
        NavigationStack {
            List {
                ForEach(day.workouts) { w in
                    NavigationLink(value: w) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(HistoryView.rowTitle(w))
                                .font(.body)
                                .foregroundStyle(Theme.Colors.textPrimary)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(w.startedAt.formatted(date: .omitted, time: .shortened))
                                .font(Theme.Fonts.secondary)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                        .frame(minHeight: Theme.Size.groupedRow, alignment: .leading)
                    }
                }
            }
            .navigationTitle(day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Workout.self) { WorkoutDetailView(workout: $0) }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents([.medium, .large])
    }
}
