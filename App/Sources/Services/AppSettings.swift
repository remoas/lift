import Foundation
import Observation
import LiftCore

/// App-wide preferences, stored on device.
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    var unit: WeightUnit { didSet { defaults.set(unit.rawValue, forKey: Keys.unit) } }
    var showOtherUnit: Bool { didSet { defaults.set(showOtherUnit, forKey: Keys.secondary) } }
    var autoStartRest: Bool { didSet { defaults.set(autoStartRest, forKey: Keys.autoRest) } }
    var workingRestSeconds: Int { didSet { defaults.set(workingRestSeconds, forKey: Keys.workingRest) } }
    var warmupRestSeconds: Int { didSet { defaults.set(warmupRestSeconds, forKey: Keys.warmupRest) } }
    var celebrateBanner: Bool { didSet { defaults.set(celebrateBanner, forKey: Keys.banner) } }
    var celebrateHaptic: Bool { didSet { defaults.set(celebrateHaptic, forKey: Keys.haptic) } }
    var plateSetKg: PlateSet { didSet { save(plateSetKg, Keys.platesKg) } }
    var plateSetLb: PlateSet { didSet { save(plateSetLb, Keys.platesLb) } }
    /// nil = never asked; true = asked and the user chose to save.
    var healthEnabled: Bool? {
        didSet { if let healthEnabled { defaults.set(healthEnabled, forKey: Keys.health) } else { defaults.removeObject(forKey: Keys.health) } }
    }

    /// Daily protein goal in grams; nil = no goal (the default, AC 124).
    var proteinGoal: Int? {
        didSet { if let proteinGoal { defaults.set(proteinGoal, forKey: Keys.proteinGoal) } else { defaults.removeObject(forKey: Keys.proteinGoal) } }
    }
    /// Write each saved meal's protein and calories to Apple Health. Off by default (AC 131).
    var mealsToHealth: Bool { didSet { defaults.set(mealsToHealth, forKey: Keys.mealsToHealth) } }

    /// Days to train in a Monday-start week. The Log line never blocks, and a
    /// rest day is never a miss. Default 3.
    var weeklyGoal: Int {
        didSet {
            let clamped = WeekConsistency.clampedGoal(weeklyGoal)
            if clamped != weeklyGoal { weeklyGoal = clamped; return }
            defaults.set(clamped, forKey: Keys.weeklyGoal)
        }
    }
    /// Optional reminder on usual training days. Off until they ask.
    var usualReminderEnabled: Bool { didSet { defaults.set(usualReminderEnabled, forKey: Keys.usualOn) } }
    /// The Finish ask has been answered (yes or not now), so it is not shown again.
    var usualReminderAsked: Bool { didSet { defaults.set(usualReminderAsked, forKey: Keys.usualAsked) } }
    /// Calendar weekdays (1 = Sunday) the reminder is set for. At most three.
    var usualReminderWeekdays: [Int] {
        didSet { defaults.set(usualReminderWeekdays, forKey: Keys.usualDays) }
    }
    /// Monday that the quiet-week line was shown for. One open per week.
    var quietWeekNoteStart: Date? {
        didSet {
            if let quietWeekNoteStart { defaults.set(quietWeekNoteStart, forKey: Keys.quietWeek) }
            else { defaults.removeObject(forKey: Keys.quietWeek) }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Ben's Bermuda gym is in pounds, so lb is the default.
        unit = WeightUnit(rawValue: defaults.string(forKey: Keys.unit) ?? "") ?? .lb
        showOtherUnit = defaults.object(forKey: Keys.secondary) as? Bool ?? false
        autoStartRest = defaults.object(forKey: Keys.autoRest) as? Bool ?? true
        workingRestSeconds = defaults.object(forKey: Keys.workingRest) as? Int ?? 120
        warmupRestSeconds = defaults.object(forKey: Keys.warmupRest) as? Int ?? 60
        celebrateBanner = defaults.object(forKey: Keys.banner) as? Bool ?? true
        celebrateHaptic = defaults.object(forKey: Keys.haptic) as? Bool ?? true
        healthEnabled = defaults.object(forKey: Keys.health) as? Bool
        proteinGoal = defaults.object(forKey: Keys.proteinGoal) as? Int
        mealsToHealth = defaults.object(forKey: Keys.mealsToHealth) as? Bool ?? false
        let storedGoal = defaults.object(forKey: Keys.weeklyGoal) as? Int ?? WeekConsistency.defaultGoal
        weeklyGoal = WeekConsistency.clampedGoal(storedGoal)
        usualReminderEnabled = defaults.bool(forKey: Keys.usualOn)
        usualReminderAsked = defaults.bool(forKey: Keys.usualAsked)
        usualReminderWeekdays = Self.weekdays(defaults, Keys.usualDays)
        quietWeekNoteStart = defaults.object(forKey: Keys.quietWeek) as? Date
        plateSetKg = Self.load(defaults, Keys.platesKg) ?? .standardKg
        plateSetLb = Self.load(defaults, Keys.platesLb) ?? .standardLb
    }

    func plates(for unit: WeightUnit) -> PlateSet { unit == .kg ? plateSetKg : plateSetLb }

    func setPlates(_ set: PlateSet) {
        if set.unit == .kg { plateSetKg = set } else { plateSetLb = set }
    }

    private func save(_ set: PlateSet, _ key: String) {
        defaults.set(try? JSONEncoder().encode(set), forKey: key)
    }

    private static func load(_ d: UserDefaults, _ key: String) -> PlateSet? {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(PlateSet.self, from: $0) }
    }

    private static func weekdays(_ d: UserDefaults, _ key: String) -> [Int] {
        if let days = d.array(forKey: key) as? [Int] { return days }
        if let days = d.array(forKey: key) as? [NSNumber] { return days.map(\.intValue) }
        return []
    }

    private enum Keys {
        static let unit = "lift.unit"
        static let secondary = "lift.showOtherUnit"
        static let autoRest = "lift.autoRest"
        static let workingRest = "lift.workingRest"
        static let warmupRest = "lift.warmupRest"
        static let banner = "lift.celebrate.banner"
        static let haptic = "lift.celebrate.haptic"
        static let platesKg = "lift.plates.kg"
        static let platesLb = "lift.plates.lb"
        static let health = "lift.health"
        static let proteinGoal = "lift.food.proteinGoal"
        static let mealsToHealth = "lift.food.health"
        static let weeklyGoal = "lift.week.goal"
        static let usualOn = "lift.usual.on"
        static let usualAsked = "lift.usual.asked"
        static let usualDays = "lift.usual.days"
        static let quietWeek = "lift.week.quietShown"
    }
}
