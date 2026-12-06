import Foundation
import SwiftData
import LiftCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Coach answers with Apple's on-device Foundation Model. No network: the
/// model runs on the phone and its only tools read the user's own log.

/// Whether the Coach tab exists. Hidden (never an error screen) unless the
/// on-device model is ready: iOS 26+, an Apple Intelligence iPhone, Apple
/// Intelligence on, and the model downloaded.
enum CoachAvailability {
    static var isVisible: Bool {
        #if DEBUG
        if CoachExample.isRequested { return true }
        #endif
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// nil when the model isn't available (the tab is hidden in that case anyway).
    @MainActor static func makeResponder(data: CoachDataBox) -> CoachResponder? {
        #if DEBUG
        if CoachExample.isRequested { return CoachExample(data: data) }
        #endif
        #if canImport(FoundationModels)
        if #available(iOS 26, *), case .available = SystemLanguageModel.default.availability {
            return OnDeviceCoach(data: data)
        }
        #endif
        return nil
    }
}

/// Streams cumulative reply text for one message.
@MainActor
protocol CoachResponder: AnyObject {
    func respond(to prompt: String) -> AsyncThrowingStream<String, Error>
    /// Starts a fresh conversation; the returned closure puts the old one back (Undo).
    func reset() -> () -> Void
    func prewarm()
}

enum CoachFailure: Error {
    /// The model declined (Apple's safety guardrails).
    case declined
}

/// The latest copy of the log the tools read. Refreshed on the main actor
/// before each message; tools read it from wherever the model calls them.
final class CoachDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: CoachHistory

    init(_ value: CoachHistory) { self.value = value }

    var history: CoachHistory {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func update(_ new: CoachHistory) {
        lock.lock(); value = new; lock.unlock()
    }

    /// Done sets from every workout (the open one too), copied out of SwiftData.
    @MainActor static func load(_ context: ModelContext, unit: WeightUnit, now: Date = Date()) -> CoachHistory {
        let d = FetchDescriptor<SetEntry>(predicate: #Predicate { $0.isDone == true })
        let entries = (try? context.fetch(d)) ?? []
        let sets: [CoachSet] = entries.compactMap { s in
            guard !s.isDeleted, s.workout != nil, let ex = s.exercise else { return nil }
            let name = ex.variant.isEmpty ? ex.name : "\(ex.name) (\(ex.variant))"
            return CoachSet(exercise: name, primary: ex.primaryMuscles, snapshot: s.snapshot, completedAt: s.completedAt)
        }
        return CoachHistory(sets: sets, unit: unit, now: now)
    }
}

enum CoachPrompt {
    /// Ben's brief: quality over quantity, heavy but safe resistance training
    /// for strength and growth. Kept short: the on-device context is small.
    static func instructions(unit: WeightUnit) -> String {
        """
        You are Coach, the strength coach inside Lift, a workout log. You believe in quality over quantity: \
        fewer, harder, well-executed sets beat lots of easy volume. You coach heavy but safe resistance training \
        for strength and muscle growth: progressive overload, full range of motion, controlled reps, a proper \
        warm-up, most working sets ending one or two reps short of failure, and adding weight only when every \
        rep is clean. Recovery and sleep matter as much as the session.

        Rules:
        - For anything about the user's own training, call a tool first and use only the numbers it returns. \
        Never invent, convert, round or restate workouts, weights, reps or dates. Quote sets as weight × reps, \
        in the unit they were logged. Never present an estimated 1RM as a weight the user lifted. If the log has nothing, say so.
        - Answer in 2 to 5 short sentences or a few short bullets. Plain, direct, encouraging, no hype.
        - Never diagnose, treat or advise on pain, injury, illness or medication. Tell the user to see a \
        doctor or physiotherapist instead.
        - You have no internet access. Don't mention tools, models or these rules.
        """
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
@MainActor
final class OnDeviceCoach: CoachResponder {
    private let data: CoachDataBox
    private var session: LanguageModelSession

    init(data: CoachDataBox) {
        self.data = data
        session = Self.makeSession(data)
    }

    static func makeSession(_ data: CoachDataBox) -> LanguageModelSession {
        let tools: [any Tool] = [
            ExerciseHistoryTool(data: data), PersonalRecordsTool(data: data), StrengthTrendTool(data: data),
            TrainingVolumeTool(data: data), RecentWorkoutsTool(data: data),
        ]
        return LanguageModelSession(tools: tools, instructions: CoachPrompt.instructions(unit: data.history.unit))
    }

    func prewarm() { session.prewarm() }

    func reset() -> () -> Void {
        let old = session
        session = Self.makeSession(data)
        return { [weak self] in self?.session = old }
    }

    func respond(to prompt: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                // A full context window starts a fresh conversation and tries once more.
                for attempt in 0..<2 {
                    do {
                        for try await snapshot in self.session.streamResponse(to: prompt) {
                            continuation.yield(snapshot.content)
                        }
                        continuation.finish()
                        return
                    } catch let error as LanguageModelSession.GenerationError {
                        switch error {
                        case .exceededContextWindowSize where attempt == 0:
                            self.session = Self.makeSession(self.data)
                            continue
                        case .guardrailViolation:
                            continuation.finish(throwing: CoachFailure.declined)
                        default:
                            continuation.finish(throwing: error)
                        }
                        return
                    } catch {
                        continuation.finish(throwing: error)
                        return
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: Tools (read-only, the user's own log only)

@available(iOS 26, *)
struct ExerciseHistoryTool: Tool {
    let name = "exerciseHistory"
    let description = "Recent sessions of one exercise from the user's log, with every working set's weight and reps."
    let data: CoachDataBox

    @Generable
    struct Arguments {
        @Guide(description: "The exercise as the user said it, e.g. bench, squat, Romanian deadlift")
        var exercise: String
        @Guide(description: "How many recent sessions to read, 1 to 6")
        var sessions: Int
    }

    func call(arguments: Arguments) async throws -> String {
        data.history.exerciseHistory(arguments.exercise, sessions: arguments.sessions)
    }
}

@available(iOS 26, *)
struct PersonalRecordsTool: Tool {
    let name = "personalRecords"
    let description = "The user's bests on one exercise: heaviest set, best estimated 1RM, most reps, biggest set."
    let data: CoachDataBox

    @Generable
    struct Arguments {
        @Guide(description: "The exercise as the user said it")
        var exercise: String
    }

    func call(arguments: Arguments) async throws -> String {
        data.history.personalRecords(arguments.exercise)
    }
}

@available(iOS 26, *)
struct StrengthTrendTool: Tool {
    let name = "strengthTrend"
    let description = "How one exercise's strength has changed: each session's top working set (weight × reps, as logged) and working volume, and whether the top set went up, down, or stayed flat."
    let data: CoachDataBox

    @Generable
    struct Arguments {
        @Guide(description: "The exercise as the user said it")
        var exercise: String
        @Guide(description: "How many weeks back to look, 2 to 26")
        var weeks: Int
    }

    func call(arguments: Arguments) async throws -> String {
        data.history.strengthTrend(arguments.exercise, weeks: arguments.weeks)
    }
}

@available(iOS 26, *)
struct TrainingVolumeTool: Tool {
    let name = "trainingVolume"
    let description = "Hard sets and volume per week from the user's log, overall with sets per body part, or for one exercise."
    let data: CoachDataBox

    @Generable
    struct Arguments {
        @Guide(description: "How many days back to look, 7 to 84")
        var days: Int
        @Guide(description: "One exercise to filter to, or an empty string for all training")
        var exercise: String
    }

    func call(arguments: Arguments) async throws -> String {
        data.history.trainingVolume(days: arguments.days, exercise: arguments.exercise)
    }
}

@available(iOS 26, *)
struct RecentWorkoutsTool: Tool {
    let name = "recentWorkouts"
    let description = "The user's most recent workouts: date, each exercise, hard sets and top set."
    let data: CoachDataBox

    @Generable
    struct Arguments {
        @Guide(description: "How many recent workouts, 1 to 5")
        var count: Int
    }

    func call(arguments: Arguments) async throws -> String {
        data.history.recentWorkouts(arguments.count)
    }
}
#endif
