import Foundation
import SwiftData
import LiftCore

// CloudKit-backed SwiftData rules: every property has a default, no unique
// constraints, and every relationship is optional with an inverse.

@Model
final class Exercise {
    var id: UUID = UUID()
    /// Stable library ID ("bench-press"); nil for custom exercises.
    var libraryID: String?
    var name: String = ""
    var primaryMusclesRaw: String = ""
    var secondaryMusclesRaw: String = ""
    var equipmentRaw: String = Equipment.barbell.rawValue
    /// The user's own choice of equipment (plate-loaded, pin-stack, fixed machine…).
    /// Kept apart from `equipmentRaw` so a seed refresh can't undo it. nil = no choice.
    var equipmentChoiceRaw: String? = nil
    /// Plate-loaded machine: 1 = one peg, 2 = a peg each side (like a bar).
    var plateLoadPoints: Int = 2
    /// Free text: wide, neutral, chin-up, assisted, weighted, incline 30°…
    var variant: String = ""
    /// Comma-separated search aliases ("RDL").
    var aliasesRaw: String = ""
    var isCustom: Bool = false
    /// Vendored media key (see ExerciseMedia); nil = placeholder tile. Customs stay nil.
    var mediaRef: String?
    /// nil = follow the global unit.
    var unitOverrideRaw: String?
    /// nil = the unit's default step (5 lb / 2.5 kg).
    var plateStep: Double?
    /// "One arm at a time" (cable fly, cable lateral raise…). Off by default.
    var oneArmAtATime: Bool = false
    /// "Start side" for a one-arm exercise: off (default), always_left, always_right, alternate.
    var startSideModeRaw: String = StartSideMode.off.rawValue
    /// Chosen bar, in `barUnit` (a plate-loaded machine's carriage or sled weight, 0 when none).
    /// nil = the standard bar for this equipment (or Settings' bar).
    var barWeight: Double? = nil
    var barUnitRaw: String? = nil
    /// Log this cable or stack machine as a pin count, not lb/kg.
    var logAsPlates: Bool = false
    /// Default rep range when the exercise is added somewhere.
    var repMin: Int = 8
    var repMax: Int = 12
    /// "Beat it" rep goal (Target rule); set from the exercise's ••• menu.
    var repGoal: Int = 10
    /// Per-exercise rest; nil = Settings' default.
    var restSec: Int?
    /// Sticky note that follows the exercise into every workout.
    var note: String = ""
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \SetEntry.exercise)
    var sets: [SetEntry]? = []

    init(id: UUID = UUID(), name: String, primary: [MuscleGroup], secondary: [MuscleGroup] = [], equipment: Equipment, variant: String = "", aliases: [String] = [], repRange: ClosedRange<Int> = 8...12, isCustom: Bool) {
        self.id = id
        self.name = name
        self.primaryMusclesRaw = MuscleGroup.join(primary)
        self.secondaryMusclesRaw = MuscleGroup.join(secondary)
        self.equipmentRaw = equipment.rawValue
        self.variant = variant
        self.aliasesRaw = aliases.joined(separator: ",")
        self.repMin = repRange.lowerBound
        self.repMax = repRange.upperBound
        self.isCustom = isCustom
    }

    /// Library row, created the first time it's picked.
    convenience init(library e: LibraryExercise) {
        self.init(id: e.rowID, name: e.name, primary: e.primaryMuscles, secondary: e.secondaryMuscles, equipment: e.equipment, variant: e.variant, aliases: e.aliases, repRange: e.repRange, isCustom: false)
        libraryID = e.id
        mediaRef = e.mediaRef
        // First time only: a leg press opens as plate-loaded, a leg curl as a pin stack.
        let suggested = MachineDefaults.suggested(equipment: e.equipment, id: e.id, name: e.name, variant: e.variant)
        equipmentChoiceRaw = EquipmentSetup.chosenRaw(suggested, stored: e.equipment.rawValue)
    }

    /// Refresh from a newer seed. Never touches the user's note, unit, rest,
    /// plate step, bar, plates mode or history.
    func apply(library e: LibraryExercise) {
        name = e.name
        primaryMuscles = e.primaryMuscles
        secondaryMuscles = e.secondaryMuscles
        equipmentRaw = e.equipment.rawValue   // the seed's word; a user's choice is separate
        variant = e.variant
        aliasesRaw = e.aliases.joined(separator: ",")
        mediaRef = e.mediaRef
    }

    var primaryMuscles: [MuscleGroup] {
        get { MuscleGroup.parse(primaryMusclesRaw) }
        set { primaryMusclesRaw = MuscleGroup.join(newValue) }
    }

    var secondaryMuscles: [MuscleGroup] {
        get { MuscleGroup.parse(secondaryMusclesRaw) }
        set { secondaryMusclesRaw = MuscleGroup.join(newValue) }
    }

    var aliases: [String] { aliasesRaw.split(separator: ",").map { String($0) } }

    var equipment: Equipment {
        get { EquipmentSetup.effective(stored: equipmentRaw, chosen: equipmentChoiceRaw) }
        set { equipmentChoiceRaw = EquipmentSetup.chosenRaw(newValue, stored: equipmentRaw) }
    }

    /// One peg or two, for a plate-loaded machine.
    var loadPoints: Int {
        get { EquipmentSetup.clampPoints(plateLoadPoints) }
        set { plateLoadPoints = EquipmentSetup.clampPoints(newValue) }
    }

    var loadKind: LoadKind {
        LoadKind.resolve(equipment: equipment, id: libraryID ?? "", name: name, variant: variant)
    }

    var searchEntry: SearchEntry {
        SearchEntry(id: id, name: name, variant: variant, aliases: aliases, primary: primaryMuscles, secondary: secondaryMuscles, equipment: equipment)
    }

    var unitOverride: WeightUnit? {
        get { unitOverrideRaw.flatMap(WeightUnit.init(rawValue:)) }
        set { unitOverrideRaw = newValue?.rawValue }
    }

    func unit(global: WeightUnit) -> WeightUnit {
        StackLoad.storedUnit(logAsPlates: logAsPlates, unitOverride: unitOverride, allowsStackPlates: equipment.allowsStackPlates, global: global)
    }

    func step(for unit: WeightUnit) -> Double {
        if unit.isPlates { return 1 }
        // A custom step is stored in the exercise's own unit.
        if let plateStep, unitOverride == nil || unitOverride == unit { return plateStep }
        return unit.defaultStep
    }

    var barUnit: WeightUnit? {
        get { barUnitRaw.flatMap(WeightUnit.init(rawValue:)) }
        set { barUnitRaw = newValue?.rawValue }
    }

    /// The bar this exercise uses, in `unit`.
    func resolvedBar(for unit: WeightUnit, settingsBar: Double? = nil) -> Double {
        BarWeight.resolved(equipment: equipment, unit: unit, chosen: barWeight, chosenUnit: barUnit, settingsBar: settingsBar)
    }

    /// First-time default; 0 when this isn't a loaded bar.
    func startingWeight(for unit: WeightUnit, settingsBar: Double? = nil) -> Double {
        BarWeight.startingWeight(equipment: equipment, unit: unit, chosen: barWeight, chosenUnit: barUnit, settingsBar: settingsBar)
    }

    var repRange: ClosedRange<Int> { min(repMin, repMax)...max(repMin, repMax) }

    var startSideMode: StartSideMode {
        get { StartSideMode.parse(startSideModeRaw) }
        set { startSideModeRaw = newValue.rawValue }
    }
}

@Model
final class Workout {
    var id: UUID = UUID()
    /// Legacy (routines were removed); always nil now.
    var routineID: UUID?
    var routineName: String = "Workout"
    var startedAt: Date = Date()
    /// nil while the workout is in progress.
    var endedAt: Date?
    var device: String = "iPhone"
    var healthKitID: String?
    var note: String = ""
    /// Logged after the fact from History (no rest timer).
    var isBackLog: Bool = false

    @Relationship(deleteRule: .cascade, inverse: \SetEntry.workout)
    var sets: [SetEntry]? = []

    init(startedAt: Date = Date()) {
        self.startedAt = startedAt
    }

    var isActive: Bool { endedAt == nil }
    /// Never a deleted set (see LiftStore.delete).
    var allSets: [SetEntry] { (sets ?? []).filter { !$0.isDeleted && $0.modelContext != nil } }
    var doneSets: [SetEntry] { allSets.filter(\.isDone) }

    /// Exercises in workout order, each with its sets in order.
    var groups: [(exercise: Exercise, sets: [SetEntry])] {
        var order: [UUID] = []
        var map: [UUID: (Exercise, [SetEntry])] = [:]
        for set in allSets.sorted(by: { ($0.exerciseOrder, $0.order) < ($1.exerciseOrder, $1.order) }) {
            guard let ex = set.exercise else { continue }
            if map[ex.id] == nil { order.append(ex.id); map[ex.id] = (ex, []) }
            map[ex.id]!.1.append(set)
        }
        return order.compactMap { id in map[id].map { (exercise: $0.0, sets: $0.1) } }
    }

    var volumeKg: Double { doneSets.filter { $0.kind != .warmup }.reduce(0) { $0 + $1.snapshot.volumeKg } }

    /// What kind of day this was (from the muscles trained) and how much it moved,
    /// for the end-of-workout comparison with the last day of the same kind.
    var daySummary: SessionSummary {
        let blocks = groups.map { g in
            (primary: g.exercise.primaryMuscles, sets: g.sets.filter { $0.isDone && $0.kind != .warmup }.count)
        }
        return SessionSummary(id: id, start: startedAt, volumeKg: volumeKg, type: DayType.classify(blocks))
    }
}

@Model
final class SetEntry {
    /// Stable across devices so the Watch (phase 2) can never duplicate a set.
    var id: UUID = UUID()
    var order: Int = 0
    var exerciseOrder: Int = 0
    var kindRaw: String = SetKind.working.rawValue
    /// The number exactly as entered…
    var weight: Double = 0
    /// …and the unit it was entered in.
    var unitRaw: String = WeightUnit.lb.rawValue
    var reps: Int = 0
    /// Set when the user changes reps this session. Later prefills keep that number.
    var repsEdited: Bool = false
    var rpe: Double?
    /// The workout slot's plan, copied in at start (and kept on swap).
    var repMin: Int = 8
    var repMax: Int = 12
    var restSeconds: Int = 120
    var note: String = ""
    /// "phone" now; "watch" in phase 2.
    var source: String = "phone"
    var isDone: Bool = false
    var doneAt: Date?
    /// When the set was really marked done, live, on the phone or Watch. Unlike
    /// `doneAt` it is never made up (back-logged workouts and sets from before
    /// this field leave it nil), so Coach only matches these to heart rate.
    var completedAt: Date?
    /// Which side this workout's exercise was started on, one arm at a time
    /// ("left" / "right"). Kept on every set of that exercise in that workout, so
    /// deleting one set doesn't lose it. nil = not noted.
    var startSideRaw: String? = nil
    var workout: Workout?
    var exercise: Exercise?

    init(order: Int, exerciseOrder: Int, kind: SetKind = .working, weight: Double, unit: WeightUnit, reps: Int, exercise: Exercise?) {
        self.order = order
        self.exerciseOrder = exerciseOrder
        self.kindRaw = kind.rawValue
        self.weight = weight
        self.unitRaw = unit.rawValue
        self.reps = reps
        self.exercise = exercise
    }

    var kind: SetKind {
        get { SetKind(rawValue: kindRaw) ?? .working }
        set { kindRaw = newValue.rawValue }
    }

    var unit: WeightUnit {
        get { WeightUnit(rawValue: unitRaw) ?? .lb }
        set { unitRaw = newValue.rawValue }
    }

    var snapshot: SetSnapshot {
        SetSnapshot(id: id, workoutID: workout?.id ?? UUID(), weight: weight, unit: unit, reps: reps, kind: kind, date: doneAt ?? workout?.startedAt ?? Date())
    }

    var logged: LoggedSet? {
        guard let ex = exercise else { return nil }
        return LoggedSet(snapshot: snapshot, exerciseID: ex.id, isDone: isDone, source: source)
    }

    /// No weight entered yet on a loaded exercise. Bodyweight and assisted
    /// sets can be logged at 0; a loaded one stays "Add weight" until typed.
    var needsWeight: Bool {
        guard weight <= 0 else { return false }
        guard let exercise else { return true }
        return exercise.loadKind == .loaded
    }
}

enum LiftSchema {
    static let models: [any PersistentModel.Type] = [Exercise.self, Workout.self, SetEntry.self, MealEntry.self, FoodItem.self]
}
