import Foundation

/// Weight or plates for a cable or stack machine.
///
/// Not a Bool. On iOS 17 and 18 a menu `Picker` whose tags are `false` / `true`
/// checks Weight as well as Plates: `false` compares equal to an empty
/// selection, so both rows look selected and the button can show both words.
/// An enum matches exactly one row on every version Lift supports.
public enum StackLoadMode: String, Codable, Hashable, Sendable, CaseIterable {
    case weight
    case plates

    public var isPlates: Bool { self == .plates }

    /// Menu row, and the closed menu. "Weight" or "Plates".
    public var title: String { isPlates ? "Plates" : "Weight" }
}

/// One answer for the field label, the closed menu, the checkmark and whether
/// lb/kg is on screen. Those used to be read from two places (the exercise
/// flag and the set's unit) and could disagree.
public enum StackLoad {
    /// What the set editor shows for the set on screen. The set's own unit
    /// wins, so a logged pound set stays Weight even if the exercise flag was
    /// switched to plates without rewriting that set.
    public struct Chrome: Equatable, Sendable {
        public var mode: StackLoadMode
        /// The word above the stepper.
        public var fieldLabel: String
        /// The closed menu, without the ▾.
        public var menuTitle: String
        /// lb/kg belongs to weight mode only.
        public var showsMassUnit: Bool
        /// The kg/lb to show, and to restore when leaving plates.
        public var massUnit: WeightUnit
        /// The unit beside the number: "lb", "kg" or "plates".
        public var unitSymbol: String
        /// The only menu row that should be checked.
        public var checked: Set<StackLoadMode> { [mode] }

        public init(mode: StackLoadMode, fieldLabel: String, menuTitle: String, showsMassUnit: Bool, massUnit: WeightUnit, unitSymbol: String) {
            self.mode = mode
            self.fieldLabel = fieldLabel
            self.menuTitle = menuTitle
            self.showsMassUnit = showsMassUnit
            self.massUnit = massUnit
            self.unitSymbol = unitSymbol
        }
    }

    /// Flag and override after choosing a mode, plus the unit sets should store.
    public struct Applied: Equatable, Sendable {
        public var mode: StackLoadMode
        public var logAsPlates: Bool
        public var unitOverride: WeightUnit?
        public var setUnit: WeightUnit

        public init(mode: StackLoadMode, logAsPlates: Bool, unitOverride: WeightUnit?, setUnit: WeightUnit) {
            self.mode = mode
            self.logAsPlates = logAsPlates
            self.unitOverride = unitOverride
            self.setUnit = setUnit
        }
    }

    public static func chrome(setUnit: WeightUnit, kind: LoadKind, showingAddedLoad: Bool, unitOverride: WeightUnit?, global: WeightUnit) -> Chrome {
        let mode: StackLoadMode = setUnit.isPlates ? .plates : .weight
        let mass = massUnit(setUnit: setUnit, unitOverride: unitOverride, global: global)
        let field: String
        if mode.isPlates {
            field = "Plates"
        } else if kind == .bodyweight && showingAddedLoad {
            field = "Added weight"
        } else {
            field = "Weight"
        }
        return Chrome(
            mode: mode,
            fieldLabel: field,
            menuTitle: mode.title,
            showsMassUnit: mode == .weight,
            massUnit: mass,
            unitSymbol: mode.isPlates ? WeightUnit.plates.symbol : mass.symbol
        )
    }

    /// Fold a `unitOverride` of `.plates` (stored before the flag existed, or
    /// written by a unit picker that listed every case) into the flag, and
    /// drop it. A plates override left in place shows up as a unit the mass
    /// picker does not offer, so the row can read plates and lb/kg at once.
    public static func migrate(logAsPlates: Bool, unitOverride: WeightUnit?, allowsStackPlates: Bool) -> (logAsPlates: Bool, unitOverride: WeightUnit?) {
        if unitOverride == .plates {
            return (logAsPlates || allowsStackPlates, nil)
        }
        let override = unitOverride?.isMass == true ? unitOverride : nil
        return (logAsPlates, override)
    }

    /// The unit new sets of this exercise take. Plates when the flag says so,
    /// or when a leftover plates override says so on a cable or stack machine.
    public static func storedUnit(logAsPlates: Bool, unitOverride: WeightUnit?, allowsStackPlates: Bool, global: WeightUnit) -> WeightUnit {
        let migrated = migrate(logAsPlates: logAsPlates, unitOverride: unitOverride, allowsStackPlates: allowsStackPlates)
        if migrated.logAsPlates { return .plates }
        if let override = migrated.unitOverride { return override }
        return global.isMass ? global : .lb
    }

    /// Pick Weight or Plates. The flag, the override and the set unit come
    /// back agreeing. `setUnit` is the set on screen (or the exercise unit
    /// when there isn't one); a mass unit that isn't the global default is
    /// kept so leaving plates restores kg rather than flipping it to lb.
    public static func apply(mode: StackLoadMode, allowsStackPlates: Bool, unitOverride: WeightUnit?, global: WeightUnit, setUnit: WeightUnit) -> Applied {
        let plates = mode.isPlates && allowsStackPlates
        var override = unitOverride?.isMass == true ? unitOverride : nil
        if plates, override == nil, setUnit.isMass, global.isMass, setUnit != global {
            override = setUnit
        }
        let mass = override ?? (global.isMass ? global : .lb)
        let resolved: StackLoadMode = plates ? .plates : .weight
        return Applied(
            mode: resolved,
            logAsPlates: plates,
            unitOverride: override,
            setUnit: resolved.isPlates ? .plates : mass
        )
    }

    /// kg or lb for the segmented control. A plate set has none of its own;
    /// use the override, then the global unit.
    static func massUnit(setUnit: WeightUnit, unitOverride: WeightUnit?, global: WeightUnit) -> WeightUnit {
        if setUnit.isMass { return setUnit }
        if let unitOverride, unitOverride.isMass { return unitOverride }
        return global.isMass ? global : .lb
    }
}
