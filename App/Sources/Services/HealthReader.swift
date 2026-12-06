import Foundation
import HealthKit
import LiftCore

/// Read-only Apple Health for Coach: workouts, heart rate, resting heart rate,
/// HRV (SDNN) and sleep. Asked for only from Coach, when a question needs it
/// (never at launch). What it reads stays in memory for one answer: it is not
/// saved, synced or sent anywhere, and the model never sees raw samples, only
/// the app-written facts built from them.
@MainActor
final class HealthReader {
    static let shared = HealthReader()
    private let store = HKHealthStore()
    private static let askedKey = "coach.health.asked"

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate),
         HKQuantityType(.heartRateVariabilitySDNN), HKCategoryType(.sleepAnalysis)]
    }

    /// Whether Coach has shown the Health sheet. iOS never says whether reading
    /// was allowed; a "no" simply reads as no data, and Coach says so.
    var hasAsked: Bool { UserDefaults.standard.bool(forKey: Self.askedKey) }

    var canAsk: Bool { isAvailable && !hasAsked }

    /// Catches a sheet answered on an earlier install or build. Never prompts.
    func refreshAskedState() async {
        guard isAvailable, !hasAsked else { return }
        if let status = try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes), status == .unnecessary {
            UserDefaults.standard.set(true, forKey: Self.askedKey)
        }
    }

    /// The system sheet (first time only). Read access only; Lift asks to write nothing new here.
    func requestAccess() async {
        guard isAvailable else { return }
        try? await store.requestAuthorization(toShare: [], read: readTypes)
        UserDefaults.standard.set(true, forKey: Self.askedKey)
    }

    /// nil until Coach has asked (the facts then say Health isn't connected).
    func loadIfAsked(for history: CoachHistory) async -> CoachHealth? {
        guard isAvailable, hasAsked else { return nil }
        let now = history.now
        let since = Calendar.current.date(byAdding: .day, value: -28, to: now) ?? now
        let recent = HKQuery.predicateForSamples(withStart: since, end: now.addingTimeInterval(60))
        let windows = history.heartRateWindows()

        var heartRate: [HeartRateSample] = []
        if !windows.isEmpty {
            let any = NSCompoundPredicate(orPredicateWithSubpredicates: windows.map {
                HKQuery.predicateForSamples(withStart: $0.start, end: $0.end)
            })
            heartRate = await quantities(.heartRate, any, unit: HKUnit.count().unitDivided(by: .minute()))
                .map { HeartRateSample(date: $0.date, bpm: $0.value) }
        }
        let resting = await quantities(.restingHeartRate, recent, unit: HKUnit.count().unitDivided(by: .minute()))
        let hrv = await quantities(.heartRateVariabilitySDNN, recent, unit: HKUnit.secondUnit(with: .milli))
        return CoachHealth(heartRate: heartRate, restingHeartRate: resting, hrv: hrv,
                           sleep: await sleep(recent), workouts: await workouts(recent))
    }

    // MARK: Queries

    private func quantities(_ id: HKQuantityTypeIdentifier, _ predicate: NSPredicate, unit: HKUnit) async -> [HealthReading] {
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
                                        sortDescriptors: [SortDescriptor(\.startDate)], limit: 20_000)
        let samples = (try? await d.result(for: store)) ?? []
        return samples.map { HealthReading(date: $0.startDate, value: $0.quantity.doubleValue(for: unit)) }
    }

    private func sleep(_ predicate: NSPredicate) async -> [SleepSegment] {
        let d = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
                                        sortDescriptors: [SortDescriptor(\.startDate)], limit: 5_000)
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let samples = (try? await d.result(for: store)) ?? []
        return samples.filter { asleep.contains($0.value) }.map { SleepSegment(start: $0.startDate, end: $0.endDate) }
    }

    private func workouts(_ predicate: NSPredicate) async -> [HealthWorkout] {
        let d = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)], limit: 500)
        let samples = (try? await d.result(for: store)) ?? []
        return samples.map { HealthWorkout(start: $0.startDate, end: $0.endDate, activity: Self.name($0.workoutActivityType)) }
    }

    static func name(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .traditionalStrengthTraining: return "Traditional Strength Training"
        case .functionalStrengthTraining: return "Functional Strength Training"
        case .running: return "Running"
        case .walking: return "Walking"
        case .cycling: return "Cycling"
        case .swimming: return "Swimming"
        case .highIntensityIntervalTraining: return "HIIT"
        case .yoga: return "Yoga"
        case .hiking: return "Hiking"
        case .rowing: return "Rowing"
        case .elliptical: return "Elliptical"
        case .stairClimbing: return "Stair Climbing"
        case .coreTraining: return "Core Training"
        case .crossTraining: return "Cross Training"
        case .soccer: return "Soccer"
        case .tennis: return "Tennis"
        case .golf: return "Golf"
        case .mixedCardio: return "Mixed Cardio"
        case .pilates: return "Pilates"
        case .flexibility: return "Flexibility"
        case .cooldown: return "Cooldown"
        default: return "Other"
        }
    }
}
