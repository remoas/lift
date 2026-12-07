import Foundation

/// One side of the body, for exercises done one arm at a time.
public enum BodySide: String, CaseIterable, Sendable, Hashable {
    case left, right

    public var opposite: BodySide { self == .left ? .right : .left }
    /// "left" / "right".
    public var word: String { rawValue }
    /// "Left" / "Right".
    public var title: String { self == .left ? "Left" : "Right" }
    /// "L" / "R".
    public var letter: String { self == .left ? "L" : "R" }
}

/// Per-exercise "Start side" setting for one-arm exercises.
/// Off (the default) shows no prompt; Always left / Always right always suggest
/// that side; Alternate suggests the opposite of the side he started on last time.
public enum StartSideMode: String, CaseIterable, Sendable, Hashable, Identifiable {
    case off
    case alwaysLeft = "always_left"
    case alwaysRight = "always_right"
    case alternate

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Off"
        case .alwaysLeft: return "Always left"
        case .alwaysRight: return "Always right"
        case .alternate: return "Alternate"
        }
    }

    /// One short line under the choices.
    public var detail: String {
        switch self {
        case .off: return "No reminder. Tap a side while logging to note which one you started on."
        case .alwaysLeft: return "Always suggests starting with your left."
        case .alwaysRight: return "Always suggests starting with your right."
        case .alternate: return "Suggests the other side from the last time you did this exercise."
        }
    }

    /// An unknown stored word reads as Off, never a crash.
    public static func parse(_ raw: String?) -> StartSideMode {
        raw.flatMap(StartSideMode.init(rawValue:)) ?? .off
    }
}

public enum StartSide {
    /// The side the prompt suggests today, or nil when there is no prompt.
    /// - Parameters:
    ///   - oneArm: the exercise's "One arm at a time" setting.
    ///   - lastStarted: the side recorded on the most recent earlier session of this
    ///     exercise that recorded one.
    public static func suggested(oneArm: Bool, mode: StartSideMode, lastStarted: BodySide?) -> BodySide? {
        guard oneArm else { return nil }
        switch mode {
        case .off: return nil
        case .alwaysLeft: return .left
        case .alwaysRight: return .right
        case .alternate: return lastStarted?.opposite ?? .left
        }
    }

    /// What the logging chip shows as today's side: what he recorded for today if
    /// he did, else the suggestion. nil = nothing chosen yet (Off, not tapped).
    public static func shown(recorded: BodySide?, suggested: BodySide?) -> BodySide? {
        recorded ?? suggested
    }

    /// One tap on the chip. With a side shown it swaps to the other; with none
    /// (Off, not tapped) the first tap notes Left.
    public static func tapped(_ shown: BodySide?) -> BodySide {
        shown?.opposite ?? .left
    }

    /// "Start with your left today".
    public static func promptText(_ side: BodySide) -> String {
        "Start with your \(side.word) today"
    }

    /// "Left first" / "Right first": what was noted, in Off mode.
    public static func notedText(_ side: BodySide) -> String {
        "\(side.title) first"
    }

    /// "L first" / "R first", for history.
    public static func historyLabel(_ side: BodySide) -> String {
        "\(side.letter) first"
    }
}
