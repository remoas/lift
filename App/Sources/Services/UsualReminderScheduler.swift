import Foundation
import UserNotifications
import LiftCore

/// Local weekly reminders for the days someone usually trains. Off until they
/// say yes. Never a daily repeat, and the system prompt is only raised here.
enum UsualReminderScheduler {
    private static func identifier(_ weekday: Int) -> String { "lift.usual.\(weekday)" }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: (1...7).map(identifier))
    }

    /// Asks only when permission is still undetermined. Returns false when
    /// notifications are off, and clears any pending reminder.
    static func enable(weekdays: [Int], hour: Int) async -> Bool {
        guard await authorize() else { cancel(); return false }
        await schedule(weekdays: weekdays, hour: hour)
        return true
    }

    static func schedule(weekdays: [Int], hour: Int) async {
        let center = UNUserNotificationCenter.current()
        cancel()
        var unique: [Int] = []
        for day in weekdays where (1...7).contains(day) && !unique.contains(day) {
            unique.append(day)
            if unique.count == UsualTraining.maxDays { break }
        }
        let safeHour = min(19, max(7, hour))
        for day in unique {
            let content = UNMutableNotificationContent()
            content.title = "Lift"
            content.body = UsualTraining.notificationBody(weekday: day)
            content.sound = .default
            var components = DateComponents()
            components.weekday = day
            components.hour = safeHour
            components.minute = 0
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            try? await center.add(UNNotificationRequest(identifier: identifier(day), content: content, trigger: trigger))
        }
    }

    private static func authorize() async -> Bool {
        #if DEBUG
        // Fixtures and UI tests never raise the system prompt.
        if Fixtures.requested != nil { return false }
        #endif
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default:
            return false
        }
    }
}
