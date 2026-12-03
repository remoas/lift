import Foundation
import SwiftData
import WidgetKit
import LiftCore

/// Writes the week snapshot the Home Screen widget reads, and keeps the
/// optional usual-day reminder in step with saved workouts.
@MainActor
enum TrainingWeekSync {
    static func publish(context: ModelContext) {
        #if DEBUG
        if Fixtures.requested != nil { return }
        #endif
        let starts = LiftStore.finishedWorkouts(context).map(\.startedAt)
        TrainingSnapshotStore.save(TrainingWeekSnapshot.make(starts: starts))
        WidgetCenter.shared.reloadTimelines(ofKind: TrainingSnapshotStore.widgetKind)
    }

    /// Reschedules the reminder from history. Does not ask for permission.
    static func refreshReminder(settings: AppSettings, context: ModelContext) {
        #if DEBUG
        if Fixtures.requested != nil { return }
        #endif
        guard settings.usualReminderEnabled else { return }
        let starts = LiftStore.finishedWorkouts(context).map(\.startedAt)
        let days = UsualTraining.scheduleWeekdays(starts: starts, fallback: settings.usualReminderWeekdays)
        settings.usualReminderWeekdays = days
        let hour = UsualTraining.reminderHour(starts: starts)
        Task { await UsualReminderScheduler.schedule(weekdays: days, hour: hour) }
    }
}
