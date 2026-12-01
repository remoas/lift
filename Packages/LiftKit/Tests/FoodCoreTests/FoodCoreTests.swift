import XCTest
@testable import FoodCore

final class FoodTableTests: XCTestCase {
    func testBundledTableLoads() {
        let t = FoodTable.bundled
        XCTAssertGreaterThan(t.foods.count, 10_000)
        let egg = t.food(named: "Egg, whole, cooked, NS as to cooking method")
        XCTAssertNotNil(egg)
        XCTAssertEqual(egg?.defaultPortion?.grams, 50)
    }

    func testEveryAliasResolves() {
        let t = FoodTable.bundled
        for (spoken, name) in FoodAliases.table {
            XCTAssertNotNil(t.food(named: name), "alias \(spoken) → \(name) is not in the USDA table")
        }
    }

    func testParseLine() {
        let t = FoodTable.parse("# c\n1\ts\tThing, NFS\t200\t10\t1 cup=50|Quantity not specified=25\nbad line\n")
        XCTAssertEqual(t.foods.count, 1)
        XCTAssertEqual(t.foods[0].kcal(grams: 50), 100)
        XCTAssertEqual(t.foods[0].portions.count, 2)
    }
}

final class MealParserTests: XCTestCase {
    func testSplitsItems() {
        let items = MealParser.parse("two eggs, toast and a protein shake")
        XCTAssertEqual(items.map(\.foodWords), ["egg", "toast", "protein shake"])
        XCTAssertEqual(items[0].quantity, 2)
        XCTAssertEqual(items[2].quantity, 1)
    }

    func testQuantityFragmentAttachesToPreviousItem() {
        let items = MealParser.parse("protein shake, 2 scoops")
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].quantity, 2)
        XCTAssertEqual(items[0].unit, .scoop)
        XCTAssertEqual(items[0].phrase, "protein shake, 2 scoops")
    }

    func testUnitsAndGrams() {
        let a = MealParser.parse("200 g chicken breast")[0]
        XCTAssertEqual(a.quantity, 200); XCTAssertEqual(a.unit, .gram); XCTAssertEqual(a.foodWords, "chicken breast")
        let b = MealParser.parse("6oz steak")[0]
        XCTAssertEqual(b.quantity, 6); XCTAssertEqual(b.unit, .ounce)
        let c = MealParser.parse("a cup of rice")[0]
        XCTAssertEqual(c.quantity, 1); XCTAssertEqual(c.unit, .cup); XCTAssertEqual(c.foodWords, "rice")
        let d = MealParser.parse("one and a half cups of oatmeal")[0]
        XCTAssertEqual(d.quantity, 1.5); XCTAssertEqual(d.unit, .cup)
        let e = MealParser.parse("½ cup greek yogurt")[0]
        XCTAssertEqual(e.quantity, 0.5); XCTAssertEqual(e.foodWords, "greek yogurt")
        let f = MealParser.parse("12 fl oz milk")[0]
        XCTAssertEqual(f.unit, .fluidOunce); XCTAssertEqual(f.quantity, 12)
    }

    func testCompoundsStayWhole() {
        let items = MealParser.parse("mac and cheese and a banana")
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].phrase, "mac and cheese")
    }

    func testFillerAndPreparation() {
        let items = MealParser.parse("For breakfast I had three scrambled eggs with oil")
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].quantity, 3)
        XCTAssertEqual(items[0].foodWords, "scrambled egg")
        XCTAssertTrue(items[0].preparation?.contains("oil") ?? false)
        let rice = MealParser.parse("rice, no oil")[0]
        XCTAssertEqual(rice.preparation, "no oil")
    }

    func testSingularize() {
        XCTAssertEqual(Text.singular("berries"), "berry")
        XCTAssertEqual(Text.singular("cookies"), "cookie")
        XCTAssertEqual(Text.singular("potatoes"), "potato")
        XCTAssertEqual(Text.singular("sandwiches"), "sandwich")
        XCTAssertEqual(Text.singular("fries"), "fries")
        XCTAssertEqual(Text.singular("eggs"), "egg")
    }

    func testEmpty() {
        XCTAssertTrue(MealParser.parse("").isEmpty)
        XCTAssertTrue(MealParser.parse("um, I had").isEmpty)
    }

    func testRangeMidpoint() {
        let t = MealParser.parse("7-8oz of tuna")
        XCTAssertEqual(t.count, 1)
        XCTAssertEqual(t[0].quantity!, 7.5, accuracy: 0.01)
        XCTAssertEqual(t[0].unit, .ounce)
        XCTAssertEqual(t[0].foodWords, "tuna")
        let spaced = MealParser.parse("7 to 8 oz tuna")
        XCTAssertEqual(spaced[0].quantity!, 7.5, accuracy: 0.01)
        XCTAssertEqual(spaced[0].unit, .ounce)
    }

    func testExplicitNutritionEachAndCals() {
        let items = MealParser.parse("4 protein bars 12 g of protein each. About 180 calories each")
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].foodWords, "protein bar")
        XCTAssertEqual(items[0].quantity, 4)
        XCTAssertEqual(items[0].resolvedProtein, 48)
        XCTAssertEqual(items[0].resolvedKcal, 720)
        XCTAssertTrue(MealParser.hasExplicitNutrition("2 keto wraps 60 cals each"))
        let wraps = MealParser.parse("2 keto wraps 60 cals each")
        XCTAssertEqual(wraps.count, 1)
        XCTAssertEqual(wraps[0].foodWords, "keto wrap")
        XCTAssertEqual(wraps[0].quantity, 2)
        XCTAssertEqual(wraps[0].resolvedKcal, 120)
    }

    func testWrapFillingsStayTogether() {
        let items = MealParser.parse("2 big tuna and sweetcorn and low fat mayo wraps")
        let words = items.map(\.foodWords)
        XCTAssertTrue(words.contains("wrap"), words.joined(separator: ", "))
        XCTAssertTrue(words.contains("tuna"), words.joined(separator: ", "))
        XCTAssertTrue(words.contains("sweetcorn"), words.joined(separator: ", "))
        XCTAssertTrue(words.contains("low fat mayo"), words.joined(separator: ", "))
        let wrap = items.first { $0.foodWords.contains("wrap") }!
        XCTAssertEqual(wrap.quantity, 2)
    }
}

final class FoodMatcherTests: XCTestCase {
    let m = FoodMatcher(table: .bundled)

    func name(_ s: String) -> String? { m.match(MealParser.parse(s)[0])?.name }

    func testAliases() {
        XCTAssertEqual(name("eggs"), "Egg, whole, cooked, NS as to cooking method")
        XCTAssertEqual(name("a protein shake"), "Nutritional powder mix, protein, NFS")
        XCTAssertEqual(name("big bowl of greek yogurt"), "Yogurt, Greek, NS as to type of milk or flavor")
        XCTAssertEqual(name("2 slices of toast"), "Bread, white, toasted")
        XCTAssertEqual(name("fried eggs"), "Egg, whole, fried, NS as to fat type")
    }

    func testSearchFindsUnaliasedFoods() {
        XCTAssertTrue(name("blueberries")?.lowercased().contains("blueberr") ?? false, name("blueberries") ?? "nil")
        XCTAssertTrue(name("cheddar cheese")?.lowercased().contains("cheddar") ?? false, name("cheddar cheese") ?? "nil")
        XCTAssertTrue(name("chicken burrito")?.lowercased().contains("burrito") ?? false, name("chicken burrito") ?? "nil")
        XCTAssertTrue(name("hummus")?.lowercased().contains("hummus") ?? false, name("hummus") ?? "nil")
    }

    func testNoMatch() {
        XCTAssertNil(name("zzqx florp"))
    }
}

final class EstimatorTests: XCTestCase {
    let e = MealEstimator(table: .bundled)

    func testTwoEggsUsesUSDAEggWeight() {
        let r = e.estimate("two eggs")
        XCTAssertEqual(r.items.count, 1)
        XCTAssertEqual(r.items[0].grams, 100, accuracy: 0.01)            // 2 × "1 egg" = 50 g
        XCTAssertEqual(r.items[0].kcal, 176, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(r.items[0].confidence, MealEstimator.askBelow)
        XCTAssertTrue(r.followUps.isEmpty)
    }

    func testScoops() {
        let r = e.estimate("protein shake, 2 scoops")
        XCTAssertEqual(r.items[0].grams, 62, accuracy: 0.01)
        XCTAssertEqual(r.items[0].protein, 48.4, accuracy: 0.2)
    }

    func testExplicitGrams() {
        let r = e.estimate("150 g chicken breast")
        XCTAssertEqual(r.items[0].grams, 150)
        XCTAssertEqual(r.items[0].confidence, 1)
    }

    func testVagueShakeAsksHowBig() {
        let r = e.estimate("a shake and two eggs")
        XCTAssertEqual(r.followUps.first?.title, "How big was the shake?")
        XCTAssertEqual(r.followUps.first?.options.map(\.label), ["1 scoop", "2 scoops"])
    }

    func testAtMostTwoFollowUps() {
        let r = e.estimate("rice, pasta, salad, oatmeal, granola")
        XCTAssertLessThanOrEqual(r.followUps.count, 2)
    }

    func testOilQuestionAndAnswer() {
        let r = e.estimate("a cup of rice")
        guard let q = r.followUps.first(where: { $0.kind == .oil }) else { return XCTFail("no oil question: \(r.followUps)") }
        XCTAssertEqual(q.title, "Was the rice cooked with oil?")
        let with = e.apply(q.options[1], to: q, in: r)
        XCTAssertGreaterThan(with.kcal, r.kcal)
        XCTAssertFalse(with.followUps.contains { $0.id == q.id })
        let noOil = e.estimate("a cup of rice, no oil")
        XCTAssertFalse(noOil.followUps.contains { $0.kind == .oil })
        XCTAssertTrue(noOil.items[0].food?.name.contains("no added fat") ?? false)
    }

    func testPortionAnswerAndNotSure() {
        let r = e.estimate("a shake")
        guard let q = r.followUps.first(where: { $0.kind == .portion }) else { return XCTFail() }
        XCTAssertEqual(e.apply(q.options[1], to: q, in: r).items[0].grams, 62, accuracy: 0.01)
        XCTAssertEqual(e.apply(q.notSure, to: q, in: r).items[0].grams, 31, accuracy: 0.01)   // USDA "Quantity not specified"
    }

    func testUnmatchedItemIsKeptWithoutNumbers() {
        let r = e.estimate("zzqx florp and a banana")
        XCTAssertEqual(r.items.count, 2)
        XCTAssertFalse(r.items[0].isEstimated)
        XCTAssertEqual(r.items[0].kcal, 0)
        XCTAssertTrue(r.hasEstimate)
    }

    func testSizes() {
        let r = e.estimate("a large apple")
        XCTAssertEqual(r.items[0].grams, 242)
    }

    func testTypedMealUsesSaidNumbersAndEstimatesTheRest() {
        let text = "4 protein bars 12 g of protein each. About 180 calories each and 2 big tuna and sweetcorn and low fat mayo wraps. The wraps were keto wraps 60 cals each and probably used about 7-8oz of tuna across the two wraps"
        let r = e.estimate(text)
        XCTAssertTrue(r.hasEstimate)
        XCTAssertNotEqual(EstimateText.mealTotal(kcal: r.kcal, protein: r.protein), EstimateText.noEstimate)

        func item(_ needle: String) -> EstimatedItem {
            guard let found = r.items.first(where: { $0.spoken.foodWords.contains(needle) || $0.displayName.lowercased().contains(needle) }) else {
                XCTFail("missing \(needle) in \(r.items.map { $0.spoken.foodWords })")
                return r.items[0]
            }
            return found
        }

        let bars = item("bar")
        XCTAssertEqual(bars.kcal, 720, accuracy: 0.01)
        XCTAssertEqual(bars.protein, 48, accuracy: 0.01)

        let wraps = item("wrap")
        XCTAssertEqual(wraps.kcal, 120, accuracy: 0.01)

        let tuna = item("tuna")
        XCTAssertEqual(tuna.grams, 7.5 * 28.3495, accuracy: 0.1)
        XCTAssertEqual(tuna.kcal, 85 * 7.5 * 28.3495 / 100, accuracy: 1)
        XCTAssertEqual(tuna.protein, 19 * 7.5 * 28.3495 / 100, accuracy: 1)

        let corn = item("sweetcorn")
        XCTAssertTrue(corn.isEstimated)
        XCTAssertGreaterThan(corn.kcal, 0)

        let mayo = item("mayo")
        XCTAssertTrue(mayo.isEstimated)
        XCTAssertGreaterThan(mayo.kcal, 0)
        XCTAssertTrue(mayo.food?.name.lowercased().contains("light") ?? false, mayo.food?.name ?? "nil")

        // Explicit 720 + 120, plus ~181 tuna, plus modest corn and light mayo.
        XCTAssertEqual(r.kcal, 720 + 120 + (85 * 7.5 * 28.3495 / 100) + corn.kcal + mayo.kcal, accuracy: 1)
        XCTAssertGreaterThan(r.protein, 48 + 30)
        XCTAssertLessThan(r.kcal, 1300)
    }
}

final class TextAndTotalsTests: XCTestCase {
    func testRounding() {
        XCTAssertEqual(EstimateText.mealTotal(kcal: 636, protein: 51.6), "About 640 kcal, 52 g protein")
        XCTAssertEqual(EstimateText.item(kcal: 154.9, protein: 12.4), "about 150 kcal, 12 g protein")
        XCTAssertEqual(EstimateText.rowProtein(17.6), "about 18 g")
        XCTAssertEqual(EstimateText.kcal(4), 0)
        XCTAssertEqual(EstimateText.mealTotal(kcal: 0, protein: 0), EstimateText.noEstimate)
        XCTAssertEqual(EstimateText.item(kcal: 0, protein: 0), EstimateText.noEstimate)
        XCTAssertEqual(DailyProtein(grams: 0, goal: nil).value(meals: 1, kcal: 0), "no estimate")
        XCTAssertEqual(DailyProtein(grams: 0, goal: nil).caption(kcal: 0, meals: 1), "Couldn’t estimate. Open a meal to add numbers.")
    }

    func testDailyTotalsOnlyCountToday() {
        let cal = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let meals: [(date: Date, protein: Double)] = [(now, 20.4), (now.addingTimeInterval(-60), 31.8), (now.addingTimeInterval(-86_400 * 2), 99)]
        let d = DailyProtein.total(meals, on: now, calendar: cal)
        XCTAssertEqual(d.rounded, 52)
        XCTAssertEqual(d.value(meals: 2), "about 52 g")
        XCTAssertNil(d.toGo)
        XCTAssertEqual(d.caption(kcal: 1283, meals: 3), "About 1,280 kcal across 3 meals.")
        XCTAssertEqual(d.caption(kcal: 420, meals: 1), "About 420 kcal across 1 meal.")
        XCTAssertEqual(DailyProtein(grams: 0, goal: nil).value(meals: 0), "0 g")
        XCTAssertEqual(DailyProtein(grams: 0, goal: nil).caption(kcal: 0, meals: 0), "Nothing logged yet today.")
        XCTAssertNil(d.progress)
        let g = DailyProtein.total(meals, on: now, calendar: cal, goal: 150)
        XCTAssertEqual(g.value(meals: 2), "about 52 of 150 g")
        XCTAssertEqual(g.toGo, 98)
        XCTAssertEqual(g.caption(kcal: 900, meals: 2), "About 98 g to go. Change the goal in Settings.")
        // Past the goal: full line, copy falls back to calories (no warning colour or text).
        XCTAssertNil(DailyProtein(grams: 160, goal: 150).toGo)
        XCTAssertEqual(DailyProtein(grams: 160, goal: 150).caption(kcal: 2000, meals: 4), "About 2,000 kcal across 4 meals.")
        XCTAssertEqual(EstimateText.grouped(12345678), "12,345,678")
        XCTAssertEqual(EstimateText.spokenName("a greek yogurt"), "A Greek yogurt")
        XCTAssertEqual(EstimateText.spokenName("two eggs"), "Two eggs")

        XCTAssertEqual(g.progress!, 52.2 / 150, accuracy: 0.001)
        XCTAssertNil(DailyProtein(grams: 10, goal: 0).goal)
        XCTAssertEqual(DailyProtein(grams: 400, goal: 150).progress, 1)
    }
}

final class VoiceGateTests: XCTestCase {
    func testGate() {
        XCTAssertEqual(VoiceGate.decide(osMajor: 26, transcriberLocales: ["en_US", "fr_FR"], preferredLanguage: "en-US"), .available)
        XCTAssertEqual(VoiceGate.decide(osMajor: 18, transcriberLocales: ["en_US"], preferredLanguage: "en-US"), .hidden(.osTooOld))
        XCTAssertEqual(VoiceGate.decide(osMajor: 17, transcriberLocales: [], preferredLanguage: "en-US"), .hidden(.osTooOld))
        XCTAssertEqual(VoiceGate.decide(osMajor: 26, transcriberLocales: ["fr-FR"], preferredLanguage: "en-US"), .hidden(.localeUnsupported))
        XCTAssertEqual(VoiceGate.decide(osMajor: 26, transcriberLocales: ["en-US"], preferredLanguage: "de-DE"), .hidden(.languageNotEnglish))
        XCTAssertEqual(VoiceGate.decide(osMajor: 17, transcriberLocales: [], preferredLanguage: "de", override: .forceOn), .available)
        XCTAssertEqual(VoiceGate.decide(osMajor: 26, transcriberLocales: ["en-US"], preferredLanguage: "en", override: .forceOff), .hidden(.forcedOff))
    }

    func testModelMapping() {
        let s = SpokenFood.fromModel(name: "protein shake", quantity: 2, unit: "scoops", preparation: nil)!
        XCTAssertEqual(s.unit, .scoop); XCTAssertEqual(s.quantity, 2); XCTAssertEqual(s.phrase, "protein shake, 2 scoops")
        let r = MealEstimator(table: .bundled).estimate([s])
        XCTAssertEqual(r.items[0].grams, 62, accuracy: 0.01)
        XCTAssertNil(SpokenFood.fromModel(name: "  ", quantity: nil, unit: nil, preparation: nil))
        XCTAssertEqual(SpokenFood.fromModel(name: "eggs", quantity: 3, unit: nil, preparation: "fried")?.phrase, "3 eggs")
    }
}
