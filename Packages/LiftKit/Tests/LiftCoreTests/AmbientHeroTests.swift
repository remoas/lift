import XCTest
@testable import LiftCore

/// Squint fix L1: the Log empty-state hero (handoff AC 2, 3, 4).
final class AmbientHeroTests: XCTestCase {
    func testDefaultClipIsBundledCC0() {
        XCTAssertTrue(LicensedMedia.videos.contains(AmbientHero.defaultStem))
        XCTAssertFalse(LicensedMedia.grok.contains(AmbientHero.defaultStem))
    }

    func testNothingLoggedUsesDefault() {
        XCTAssertEqual(AmbientHero.media(recentMediaRefs: []).videoStem, AmbientHero.defaultStem)
    }

    func testPicksNewestExerciseWithBundledClip() {
        let refs: [String?] = [nil, "still:barbell-curl", "video:barbell-squat", "video:barbell-curl"]
        XCTAssertEqual(AmbientHero.media(recentMediaRefs: refs).videoStem, "barbell-squat")
    }

    func testSkipsGrokClipsAndUnknownKeys() {
        let refs: [String?] = ["video:bench-press", "bogus", "video:barbell-curl"]
        XCTAssertTrue(LicensedMedia.grok.contains("bench-press"))
        XCTAssertEqual(AmbientHero.media(recentMediaRefs: refs).videoStem, "barbell-curl")
    }

    func testOnlyGrokOrNoMediaFallsBackToDefault() {
        XCTAssertEqual(AmbientHero.media(recentMediaRefs: ["video:bench-press", nil]).videoStem, AmbientHero.defaultStem)
    }

    func testReduceMotionAndLowPowerNeverPlay() {
        XCTAssertTrue(AmbientHero.playsClip(reduceMotion: false, lowPower: false))
        XCTAssertFalse(AmbientHero.playsClip(reduceMotion: true, lowPower: false))
        XCTAssertFalse(AmbientHero.playsClip(reduceMotion: false, lowPower: true))
    }
}

/// Squint fix AC 9: no Ember (`Theme.Colors.accent`) text on a tappable label in the
/// two workout files. Reads the sources, so a regression fails `swift test`.
final class EmberControlLintTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Lines where Ember text (`Theme.Colors.accent` / `accentText`, not accentSoft or
    /// accentPressed) styles the label of a `Button`: the line itself or the next 6 lines,
    /// up to the next Button. A Button with `.fill`/`.background` Ember is a control fill, not text.
    private func emberButtonLines(_ text: String) -> [String] {
        let lines = text.components(separatedBy: "\n")
        let ember = try! NSRegularExpression(pattern: #"foregroundStyle\(.*Theme\.Colors\.accent(Text)?(?![A-Za-z])"#)
        var hits: [String] = []
        for (i, line) in lines.enumerated() where line.contains("Button") && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
            var j = i
            while j < min(lines.count, i + 7) {
                if j > i, lines[j].contains("Button") { break }
                let range = NSRange(lines[j].startIndex..., in: lines[j])
                if ember.firstMatch(in: lines[j], range: range) != nil { hits.append("\(j + 1): \(lines[j].trimmingCharacters(in: .whitespaces))") }
                j += 1
            }
        }
        return hits
    }

    func testNoEmberButtonLabelInWorkoutViews() throws {
        for file in ["App/Sources/Views/Workout/ActiveWorkoutView.swift", "App/Sources/Views/Workout/SetRowView.swift", "App/Sources/Views/Components/TickRing.swift"] {
            XCTAssertEqual(emberButtonLines(try source(file)), [], "Ember on a tappable label in \(file)")
        }
    }

    func testCurrentSetRingAndPromptAreInk() throws {
        let ring = try source("App/Sources/Views/Components/TickRing.swift")
        XCTAssertFalse(ring.contains("case .current: return Theme.Colors.accent"))
        let row = try source("App/Sources/Views/Workout/SetRowView.swift")
        XCTAssertFalse(row.contains("model.state == .current ? Theme.Colors.accentText"))
    }
}
