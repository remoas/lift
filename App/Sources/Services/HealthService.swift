import Foundation
import HealthKit

/// Writes finished workouts to Apple Health as Traditional Strength Training,
/// and (opt-in, off by default) each meal's protein and energy as a food correlation.
@MainActor
final class HealthService {
    static let shared = HealthService()
    private let store = HKHealthStore()

    enum Status { case notSetUp, on, denied, unavailable }
    enum SaveResult: Equatable { case saved(UUID), denied, failed, unavailable }

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func status(userEnabled: Bool?) -> Status {
        guard isAvailable else { return .unavailable }
        switch store.authorizationStatus(for: HKObjectType.workoutType()) {
        case .sharingAuthorized: return userEnabled == false ? .notSetUp : .on
        case .sharingDenied: return .denied
        default: return .notSetUp
        }
    }

    /// Shows the system prompt (first time only; later calls return at once).
    func requestAccess() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
        } catch {
            return false
        }
        return store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    func save(start: Date, end: Date, routineName: String, workoutID: UUID) async -> SaveResult {
        guard isAvailable else { return .unavailable }
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return .denied }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        do {
            try await builder.beginCollection(at: start)
            try await builder.addMetadata([
                HKMetadataKeyExternalUUID: workoutID.uuidString,
                HKMetadataKeyWorkoutBrandName: "Lift",
            ])
            try await builder.endCollection(at: max(end, start.addingTimeInterval(60)))
            guard let workout = try await builder.finishWorkout() else { return .failed }
            return .saved(workout.uuid)
        } catch {
            return .failed
        }
    }

    // MARK: Meals (AC 131)

    private var foodTypes: Set<HKSampleType> {
        [HKQuantityType(.dietaryProtein), HKQuantityType(.dietaryEnergyConsumed), HKCorrelationType(.food)]
    }
    private var foodShareTypes: Set<HKSampleType> {
        [HKQuantityType(.dietaryProtein), HKQuantityType(.dietaryEnergyConsumed)]
    }

    /// Asked from Settings when "Save meals to Apple Health" is turned on, never at first save.
    func requestFoodAccess() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: foodShareTypes, read: [])
        } catch {
            return false
        }
        return store.authorizationStatus(for: HKQuantityType(.dietaryProtein)) == .sharingAuthorized
    }

    /// One food correlation per meal with dietaryProtein (g) and dietaryEnergyConsumed (kcal).
    func saveMeal(id: UUID, title: String, kcal: Double, protein: Double, at date: Date) async -> UUID? {
        guard isAvailable, store.authorizationStatus(for: HKQuantityType(.dietaryProtein)) == .sharingAuthorized else { return nil }
        let meta: [String: Any] = [HKMetadataKeyExternalUUID: id.uuidString, HKMetadataKeyFoodType: title]
        var objects = Set<HKSample>()
        if protein > 0 {
            objects.insert(HKQuantitySample(type: HKQuantityType(.dietaryProtein), quantity: HKQuantity(unit: .gram(), doubleValue: protein), start: date, end: date, metadata: meta))
        }
        if kcal > 0, store.authorizationStatus(for: HKQuantityType(.dietaryEnergyConsumed)) == .sharingAuthorized {
            objects.insert(HKQuantitySample(type: HKQuantityType(.dietaryEnergyConsumed), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal), start: date, end: date, metadata: meta))
        }
        guard !objects.isEmpty else { return nil }
        let food = HKCorrelation(type: HKCorrelationType(.food), start: date, end: date, objects: objects, metadata: meta)
        do {
            try await store.save(food)
            return food.uuid
        } catch {
            return nil
        }
    }

    /// Undo / delete: removes the correlation and the samples inside it.
    func deleteMeal(healthKitID: String) async {
        guard isAvailable, let uuid = UUID(uuidString: healthKitID) else { return }
        let predicate = HKQuery.predicateForObject(with: uuid)
        let correlation: HKCorrelation? = await withCheckedContinuation { cont in
            let q = HKCorrelationQuery(type: HKCorrelationType(.food), predicate: predicate, samplePredicates: nil) { _, results, _ in
                cont.resume(returning: results?.first)
            }
            store.execute(q)
        }
        guard let correlation else { return }
        var all: [HKObject] = Array(correlation.objects)
        all.append(correlation)
        try? await store.delete(all)
    }
}
