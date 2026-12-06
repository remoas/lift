import Foundation

/// Which kind of machine a library exercise is, the first time its row is made.
/// The seed only says "machine". These names are plate-loaded in nearly every
/// gym (leg press, hack squat, T-bar row, Hammer Strength "leverage" lines), so
/// they open as Plate-loaded; every other machine opens as Pin-stack. Cardio
/// machines stay as the seed says. Ben can change any of them per exercise,
/// and a change is never overwritten by a seed refresh.
public enum MachineDefaults {
    static let plateLoaded = ["leg press", "hack squat", "pendulum", "belt squat", "t-bar", "v-squat", "lying machine squat",
                              "leverage", "plate-loaded", "plate loaded", "hip thrust machine", "calf press", "standing calf raise",
                              "reverse hyperextension", "tibialis raise", "chest-supported"]
    static let cardio = ["bicycling", "bike", "elliptical", "treadmill", "rowing", "stairmaster", "step mill", "ski machine"]

    /// The equipment a new row of this library exercise starts with.
    public static func suggested(equipment: Equipment, id: String = "", name: String = "", variant: String = "") -> Equipment {
        guard equipment == .machine else { return equipment }
        let text = Search.fold([id.replacingOccurrences(of: "-", with: " "), name, variant].joined(separator: " "))
        if cardio.contains(where: { text.contains($0) }) { return .machine }
        if plateLoaded.contains(where: { text.contains($0) }) { return .plateMachine }
        return .machine
    }
}

/// What the equipment saved on an exercise means.
public enum EquipmentSetup {
    /// The equipment in use: the user's choice when there is one, else what the
    /// seed (or the creation form) stored. An unknown word is `.other`, never a crash.
    public static func effective(stored: String, chosen: String?) -> Equipment {
        if let chosen, let e = Equipment(rawValue: chosen) { return e }
        return Equipment(rawValue: stored) ?? .other
    }

    /// The value to keep as the user's choice: nil when it is just the stored one.
    public static func chosenRaw(_ new: Equipment, stored: String) -> String? {
        new.rawValue == stored ? nil : new.rawValue
    }

    /// What has to change on an exercise when its equipment changes.
    public struct Change: Equatable, Sendable {
        /// The saved bar (or carriage) no longer means the same thing.
        public var clearsBar: Bool
        /// A pin count only makes sense on a cable or pin stack.
        public var clearsLogAsPlates: Bool
    }

    public static func change(from old: Equipment, to new: Equipment, logAsPlates: Bool) -> Change {
        Change(clearsBar: old.loadsPlates != new.loadsPlates || old.isPlateMachine != new.isPlateMachine || old == .ezBar || new == .ezBar,
               clearsLogAsPlates: logAsPlates && !new.allowsStackPlates)
    }

    /// Load points for a plate-loaded machine: one peg or two (one each side).
    public static func clampPoints(_ points: Int) -> Int { points == 1 ? 1 : 2 }
}
