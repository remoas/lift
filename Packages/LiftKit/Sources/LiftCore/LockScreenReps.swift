import Foundation

/// Which reps a Lock Screen / Island "Log set" saves (lock-screen reps bug, 9 Dec 2026).
///
/// The −/+ stepper writes the chosen reps onto the due set straight away
/// (`repsEdited`), so the saved set is the source of truth. The Live Activity's
/// content state is only a picture of it: `Activity.update` is asynchronous and
/// later rebuilds (rest over, Ready, the 2 s highlight settling) can lag or
/// carry an older copy. So an edited due set always wins over the Activity.
public enum LockScreenReps {
    public static let range = 1...99

    public static func clamp(_ reps: Int) -> Int {
        min(range.upperBound, max(range.lowerBound, reps))
    }

    /// The reps the stepper starts from on a −/+ tap: what the user already
    /// chose on the due set, else what the Activity shows.
    public static func stepperBase(dueReps: Int?, dueEdited: Bool, activityReps: Int) -> Int {
        if dueEdited, let dueReps { return clamp(dueReps) }
        return clamp(activityReps)
    }

    /// The reps "Log set" saves. nil only when there is no due set.
    public static func repsToLog(dueReps: Int?, dueEdited: Bool, activityReps: Int?) -> Int? {
        if dueEdited, let dueReps { return clamp(dueReps) }
        if let activityReps { return clamp(activityReps) }
        return dueReps.map(clamp)
    }

    /// The reps a rebuilt Activity shows for the due set. Keeps a stepper value
    /// the user chose for this same due set, in every phase (including a rest
    /// that ended while Lift was suspended, where the stored phase is still
    /// `.resting` and only the system's stale flag shows Rest over).
    public static func displayedReps(ruleReps: Int, dueReps: Int?, dueEdited: Bool,
                                     activityReps: Int?, activityShowsSameDueSet: Bool) -> Int {
        if dueEdited, let dueReps { return clamp(dueReps) }
        if activityShowsSameDueSet, let activityReps { return clamp(activityReps) }
        return ruleReps
    }
}
