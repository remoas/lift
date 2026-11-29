import SwiftUI
import SwiftData
import LiftCore

/// Log, nothing added yet (redesign v2 AC 143, frame 01): the date, a week strip,
/// one line about the last session, **Add exercise** (the only Ember fill) and up
/// to four recent lifts with their Beat target and a neutral + that adds the lift
/// to today. No routine names, rotation or "Next up".
struct LogHome: View {
    let session: WorkoutSession
    var onAdd: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(CloudSyncMonitor.self) private var cloud
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var finished: [Workout]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s5) {
            Text(Date().formatted(.dateTime.day().month(.wide)))
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.Colors.textSecondary)
                .padding(.top, -Theme.Spacing.s3)
            WeekStrip(entries: finished.prefix(14).map { HistoryCalendar.Entry($0) })
            if cloud.isRestoring {
                restoringCard
            } else if cloud.restoreFailed {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Couldn't reach iCloud. Your workouts will come over when you're back online.")
                        .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                    Button("Try again") { cloud.retry() }.buttonStyle(TextActionStyle())
                }
            }
            if let last = finished.first {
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
