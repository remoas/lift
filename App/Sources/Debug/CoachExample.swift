#if DEBUG
import Foundation
import LiftCore

/// DEBUG screenshots only (`-LiftFixture co-…`). Simulators can't run the
/// on-device model, so this stands in for it: it streams the real tool text
/// for the fixture log, and the screen carries a banner saying the replies are
/// an example, not the model's. Never in a Release build.
@MainActor
final class CoachExample: CoachResponder {
    nonisolated static var isRequested: Bool { Fixtures.requested?.hasPrefix("co-") == true && Fixtures.requested != "co-00-hidden" }
    /// co-04 holds on the skeleton.
    nonisolated static var holds: Bool { Fixtures.requested == "co-04-thinking" }

    private let data: CoachDataBox
    init(data: CoachDataBox) { self.data = data }

    func prewarm() {}
    func reset() -> () -> Void { {} }

    func respond(to prompt: String) -> AsyncThrowingStream<String, Error> {
        // Facts are composed by CoachChat; this only supplies a short coaching line.
        let text = CoachComposer.defaultCoaching
        return AsyncThrowingStream { continuation in
            let task = Task {
                if Self.holds { try? await Task.sleep(for: .seconds(600)) }
                var shown = ""
                for word in text.split(separator: " ", omittingEmptySubsequences: false) {
                    shown += (shown.isEmpty ? "" : " ") + word
                    continuation.yield(shown)
                    try? await Task.sleep(for: .milliseconds(12))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
#endif
