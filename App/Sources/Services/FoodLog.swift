import Foundation
import Observation
import SwiftData
import FoodCore

/// Meals on the Log: today's list and protein total, save / edit / delete with
/// 5 s Undo toasts (no confirm dialogs), and the optional Apple Health write.
@Observable
@MainActor
final class FoodLog {
    static let shared = FoodLog()

    /// Meals waiting out a delete's Undo window: hidden now, deleted on commit.
    private(set) var hidden: Set<UUID> = []
    /// Whether the mic shows (AC 125). nil until checked at launch.
    private(set) var voice: VoiceGate.Decision?
    /// Loaded off the main thread on first use (1.6 MB table).
    private var estimatorTask: Task<MealEstimator, Never>?

    var voiceAvailable: Bool { voice == .available }

    // MARK: Estimating

    func estimator() async -> MealEstimator {
        if estimatorTask == nil { estimatorTask = Task.detached(priority: .userInitiated) { MealEstimator(table: .bundled) } }
        return await estimatorTask!.value
    }

    /// Warm the table so the first estimate is instant.
    func prepare() {
        if estimatorTask == nil { estimatorTask = Task.detached(priority: .utility) { MealEstimator(table: .bundled) } }
        Task { await refreshVoiceGate() }
    }

    func refreshVoiceGate() async {
        #if DEBUG
        if let forced = FoodFixtures.voice { voice = forced; return }
        #endif
        voice = await VoiceSupport.decide()
    }

    // MARK: Reading

    func today(_ meals: [MealEntry], now: Date = Date()) -> [MealEntry] {
        let cal = Calendar.current
        return meals.filter { cal.isDate($0.loggedAt, inSameDayAs: now) && !hidden.contains($0.id) }
            .sorted { $0.loggedAt < $1.loggedAt }
    }

    func protein(_ meals: [MealEntry], goal: Int?, now: Date = Date()) -> DailyProtein {
        DailyProtein.total(today(meals, now: now).map { (date: $0.loggedAt, protein: $0.protein) }, on: now, goal: goal)
    }

    // MARK: Writing

    /// Saves the meal now, then offers Undo for 5 s (AC 131).
    @discardableResult
    func save(_ draft: MealDraft, context: ModelContext, settings: AppSettings, toasts: ToastCenter) -> MealEntry {
        let meal = MealEntry(title: draft.title, source: draft.source, transcript: draft.transcript)
        context.insert(meal)
        for (i, d) in draft.items.enumerated() {
            let item = FoodItem(order: i, name: d.name, kcal: d.kcal, protein: d.protein)
            item.grams = d.grams
            item.fdcId = d.fdcId
            item.usdaName = d.usdaName
            item.portionLabel = d.portionLabel
            item.note = d.note
            item.edited = d.edited
            context.insert(item)
            item.meal = meal
        }
        _ = LiftStore.save(context)
        let health = settings.mealsToHealth
        var healthTask: Task<Void, Never>?
        if health {
            let id = meal.id, title = meal.title, kcal = meal.kcal, protein = meal.protein, at = meal.loggedAt
            healthTask = Task {
                if let uuid = await HealthService.shared.saveMeal(id: id, title: title, kcal: kcal, protein: protein, at: at) {
                    meal.healthKitID = uuid.uuidString
                    _ = LiftStore.save(context)
                }
            }
        }
        toasts.show("Meal saved", undo: { [weak self] in
            Task { @MainActor in
                await healthTask?.value
                self?.remove(meal, context: context)
            }
        })
        return meal
    }

    /// Delete from the Log: hidden at once, deleted when the Undo window ends (AC 130).
    func delete(_ meal: MealEntry, context: ModelContext, toasts: ToastCenter) {
        hidden.insert(meal.id)
        toasts.show("Meal deleted", undo: { [weak self] in
            self?.hidden.remove(meal.id)
        }, onCommit: { [weak self] in
            self?.hidden.remove(meal.id)
            self?.remove(meal, context: context)
        })
    }

    /// Removes a meal item from a saved meal with Undo.
    func delete(_ item: FoodItem, from meal: MealEntry, context: ModelContext, toasts: ToastCenter) {
        let snapshot = ItemDraft(item)
        let order = item.order
        context.delete(item)
        _ = LiftStore.save(context)
        refreshHealth(meal, context: context)
        toasts.show("Item deleted", undo: { [weak self] in
            let restored = snapshot.make(order: order)
            context.insert(restored)
            restored.meal = meal
            _ = LiftStore.save(context)
            self?.refreshHealth(meal, context: context)
        })
    }

    /// Edited numbers or name on a saved meal: re-save, and rewrite Health if it was written.
    func edited(_ meal: MealEntry, context: ModelContext) {
        meal.title = MealDraft.title(for: meal.sortedItems.map(\.name))
        _ = LiftStore.save(context)
        refreshHealth(meal, context: context)
    }

    private func remove(_ meal: MealEntry, context: ModelContext) {
        if let hk = meal.healthKitID { Task { await HealthService.shared.deleteMeal(healthKitID: hk) } }
        context.delete(meal)
        _ = LiftStore.save(context)
    }

    private func refreshHealth(_ meal: MealEntry, context: ModelContext) {
        guard let old = meal.healthKitID else { return }
        let id = meal.id, title = meal.title, kcal = meal.kcal, protein = meal.protein, at = meal.loggedAt
        Task {
            await HealthService.shared.deleteMeal(healthKitID: old)
            let new = await HealthService.shared.saveMeal(id: id, title: title, kcal: kcal, protein: protein, at: at)
            meal.healthKitID = new?.uuidString
            _ = LiftStore.save(context)
        }
    }
}

/// An unsaved meal on the Parsed sheet.
struct MealDraft: Equatable {
    var title: String
    var source: String
    var transcript: String
    var items: [ItemDraft]

    var kcal: Double { items.reduce(0) { $0 + $1.kcal } }
    var protein: Double { items.reduce(0) { $0 + $1.protein } }
    /// The source line shows only while a figure still comes from the table (AC 129).
    var hasUSDA: Bool { items.contains(\.fromUSDA) }

    init(title: String, source: String, transcript: String, items: [ItemDraft]) {
        self.title = title; self.source = source; self.transcript = transcript; self.items = items
    }

    init(estimate: MealEstimate, transcript: String) {
        let items = estimate.items.map(ItemDraft.init)
        self.init(title: Self.title(for: items.map(\.name)), source: "voice", transcript: transcript, items: items)
    }

    /// "Two eggs, toast and a protein shake" → Log row title.
    static func title(for names: [String]) -> String {
        let n = names.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = n.first else { return "Meal" }
        var parts = [first] + n.dropFirst().map { $0.prefix(1).lowercased() + $0.dropFirst() }
        if parts.count == 1 { return first }
        let last = parts.removeLast()
        return parts.joined(separator: ", ") + " and " + last
    }
}

struct ItemDraft: Equatable, Identifiable {
    var id = UUID()
    var name: String
    var kcal: Double
    var protein: Double
    var grams: Double = 0
    var fdcId: Int = 0
    var usdaName: String = ""
    var portionLabel: String = ""
    var note: String = ""
    var edited: Bool = false
    /// False when nothing in the table matched: no numbers were invented (AC 133).
    var matched: Bool = true

    var fromUSDA: Bool { fdcId != 0 && !edited }

    init(name: String, kcal: Double, protein: Double, edited: Bool, matched: Bool = true) {
        self.name = name; self.kcal = kcal; self.protein = protein; self.edited = edited; self.matched = matched
    }

    init(_ e: EstimatedItem) {
        name = e.displayName
        kcal = e.kcal
        protein = e.protein
        grams = e.grams
        fdcId = e.food?.fdcId ?? 0
        usdaName = e.food?.name ?? ""
        portionLabel = e.portionLabel ?? ""
        matched = e.isEstimated
    }

    init(_ item: FoodItem) {
        name = item.name; kcal = item.kcal; protein = item.protein; grams = item.grams; fdcId = item.fdcId
        usdaName = item.usdaName; portionLabel = item.portionLabel; note = item.note; edited = item.edited
    }

    func make(order: Int) -> FoodItem {
        let i = FoodItem(order: order, name: name, kcal: kcal, protein: protein)
        i.grams = grams; i.fdcId = fdcId; i.usdaName = usdaName; i.portionLabel = portionLabel; i.note = note; i.edited = edited
        return i
    }
}
