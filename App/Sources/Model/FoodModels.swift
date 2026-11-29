import Foundation
import SwiftData

// Same CloudKit rules as Models.swift: defaults everywhere, no unique
// constraints, optional relationships with inverses.

/// One meal on the Log ("Two eggs, toast and a protein shake").
@Model
final class MealEntry {
    var id: UUID = UUID()
    var loggedAt: Date = Date()
    /// Shown on the Log row.
    var title: String = ""
    /// "voice" or "typed".
    var source: String = "typed"
    /// What was heard, kept so a meal can be re-checked later.
    var transcript: String = ""
    /// The Apple Health food correlation, when one was written.
    var healthKitID: String?

    @Relationship(deleteRule: .cascade, inverse: \FoodItem.meal)
    var items: [FoodItem]? = []

    init(title: String, source: String, transcript: String = "", loggedAt: Date = Date()) {
        self.title = title
        self.source = source
        self.transcript = transcript
        self.loggedAt = loggedAt
    }

    var sortedItems: [FoodItem] {
        (items ?? []).filter { !$0.isDeleted && $0.modelContext != nil }.sorted { $0.order < $1.order }
    }
    var kcal: Double { sortedItems.reduce(0) { $0 + $1.kcal } }
    var protein: Double { sortedItems.reduce(0) { $0 + $1.protein } }
}

/// One food in a meal. Numbers are estimates: USDA-derived unless `edited`.
@Model
final class FoodItem {
    var id: UUID = UUID()
    var order: Int = 0
    var name: String = ""
    var kcal: Double = 0
    var protein: Double = 0
    /// Grams the estimate assumed (0 for typed items).
    var grams: Double = 0
    /// USDA FoodData Central id; 0 when the item was typed.
    var fdcId: Int = 0
    var usdaName: String = ""
    var portionLabel: String = ""
    var note: String = ""
    /// The user typed or changed the numbers, so they no longer come from USDA.
    var edited: Bool = false
    var meal: MealEntry?

    init(order: Int, name: String, kcal: Double, protein: Double) {
        self.order = order
        self.name = name
        self.kcal = kcal
        self.protein = protein
    }

    /// Drives the "Source: USDA FoodData Central" line (AC 129).
    var fromUSDA: Bool { fdcId != 0 && !edited }
}
