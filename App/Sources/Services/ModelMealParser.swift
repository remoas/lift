import Foundation
import FoodCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Splits a spoken meal into foods and portions. Apple's on-device Foundation
/// Model when it is available (names and portions only, never numbers we
/// show); otherwise, or if it is slow or fails, the keyword parser.
enum MealUnderstanding {
    static func estimate(_ transcript: String, with estimator: MealEstimator) async -> MealEstimate {
        let keyword = estimator.estimate(transcript)
        #if canImport(FoundationModels)
        // When the user stated calories or protein, keep the keyword parse so
        // those numbers aren't dropped by a model that only splits foods.
        if #available(iOS 26, *), !MealParser.hasExplicitNutrition(transcript),
           let spoken = await ModelParser.parse(transcript), !spoken.isEmpty {
            let annotated = MealParser.mergingNutrition(spoken, from: transcript)
            let model = estimator.estimate(annotated)
            // Keep the keyword split (the user's own words) unless the model finds more foods.
            let matched = { (e: MealEstimate) in e.items.filter(\.isEstimated).count }
            if matched(model) > matched(keyword) { return model }
        }
        #endif
        return keyword
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
@Generable
struct SpokenMeal {
    @Guide(description: "Each separate food or drink the person said, in the order said")
    var foods: [SpokenItem]
}

@available(iOS 26, *)
@Generable
struct SpokenItem {
    @Guide(description: "The food as said, in a few plain words, singular, e.g. \"egg\", \"protein shake\", \"greek yogurt\"")
    var name: String
    @Guide(description: "How many or how much, as a number; 0 if not said")
    var quantity: Double
    @Guide(description: "The unit if said, e.g. \"g\", \"oz\", \"cup\", \"slice\", \"scoop\"; empty if none")
    var unit: String
    @Guide(description: "Cooking words if said, e.g. \"fried\", \"with oil\", \"no oil\"; empty if none")
    var preparation: String
}

@available(iOS 26, *)
enum ModelParser {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    /// nil when the model is unavailable, errs, or takes longer than 4 s.
    static func parse(_ text: String) async -> [SpokenFood]? {
        guard isAvailable else { return nil }
        return await withTaskGroup(of: [SpokenFood]?.self) { group in
            group.addTask {
                do {
                    let session = LanguageModelSession(instructions: """
                        You split what someone said they ate into separate foods with their amounts. \
                        Only use words the person said. Never estimate calories or nutrients.
                        """)
                    let response = try await session.respond(to: text, generating: SpokenMeal.self)
                    return response.content.foods.compactMap {
                        SpokenFood.fromModel(name: $0.name, quantity: $0.quantity > 0 ? $0.quantity : nil,
                                             unit: $0.unit.isEmpty ? nil : $0.unit,
                                             preparation: $0.preparation.isEmpty ? nil : $0.preparation)
                    }
                } catch {
                    return nil
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(4))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
#endif
