import XCTest
@testable import LiftCore

final class StartSideTests: XCTestCase {
    // MARK: Off (the default): no prompt, whatever last time was

    func testOffNeverSuggests() {
        XCTAssertNil(StartSide.suggested(oneArm: true, mode: .off, lastStarted: nil))
        XCTAssertNil(StartSide.suggested(oneArm: true, mode: .off, lastStarted: .left))
        XCTAssertNil(StartSide.suggested(oneArm: true, mode: .off, lastStarted: .right))
    }

    func testDefaultModeIsOff() {
        XCTAssertEqual(StartSideMode.parse(nil), .off)
        XCTAssertEqual(StartSideMode.parse(""), .off)
        XCTAssertEqual(StartSideMode.parse("something-new"), .off)
        XCTAssertEqual(StartSideMode.parse("alternate"), .alternate)
        XCTAssertEqual(StartSideMode.parse("always_left"), .alwaysLeft)
        XCTAssertEqual(StartSideMode.parse("always_right"), .alwaysRight)
    }

    // MARK: Always left / Always right: fixed, ignores history

    func testAlwaysLeft() {
        for last in [nil, .left, .right] as [BodySide?] {
            XCTAssertEqual(StartSide.suggested(oneArm: true, mode: .alwaysLeft, lastStarted: last), .left)
        }
    }

    func testAlwaysRight() {
        for last in [nil, .left, .right] as [BodySide?] {
            XCTAssertEqual(StartSide.suggested(oneArm: true, mode: .alwaysRight, lastStarted: last), .right)
        }
    }

    // MARK: Alternate: opposite of last time, Left with no history

    func testAlternateNoHistoryStartsLeft() {
        XCTAssertEqual(StartSide.suggested(oneArm: true, mode: .alternate, lastStarted: nil), .left)
    }

    func testAlternateIsOppositeOfLastTime() {
        XCTAssertEqual(StartSide.suggested(oneArm: true, mode: .alternate, lastStarted: .left), .right)
        XCTAssertEqual(StartSide.suggested(oneArm: true, mode: .alternate, lastStarted: .right), .left)
    }

    func testAlternateOverSessions() {
        // Session by session, each recording what the prompt said.
        var last: BodySide? = nil
        var seen: [BodySide] = []
        for _ in 0..<4 {
            let today = StartSide.suggested(oneArm: true, mode: .alternate, lastStarted: last)!
            seen.append(today)
            last = today
        }
        XCTAssertEqual(seen, [.left, .right, .left, .right])
    }

    // MARK: Not a one-arm exercise: nothing, in every mode

    func testNotOneArmNeverSuggests() {
        for mode in StartSideMode.allCases {
            XCTAssertNil(StartSide.suggested(oneArm: false, mode: mode, lastStarted: .left))
        }
    }

    // MARK: One-tap swap

    func testShownPrefersWhatWasRecordedToday() {
        XCTAssertEqual(StartSide.shown(recorded: .right, suggested: .left), .right)
        XCTAssertEqual(StartSide.shown(recorded: nil, suggested: .left), .left)
        XCTAssertNil(StartSide.shown(recorded: nil, suggested: nil))
    }

    func testTapSwapsOrNotesLeftFirst() {
        XCTAssertEqual(StartSide.tapped(.left), .right)
        XCTAssertEqual(StartSide.tapped(.right), .left)
        XCTAssertEqual(StartSide.tapped(nil), .left)
    }

    func testText() {
        XCTAssertEqual(StartSide.promptText(.left), "Start with your left today")
        XCTAssertEqual(StartSide.promptText(.right), "Start with your right today")
        XCTAssertEqual(StartSide.notedText(.right), "Right first")
        XCTAssertEqual(StartSide.historyLabel(.left), "L first")
        XCTAssertEqual(StartSide.historyLabel(.right), "R first")
        XCTAssertEqual(StartSideMode.allCases.map(\.title), ["Off", "Always left", "Always right", "Alternate"])
    }
}
