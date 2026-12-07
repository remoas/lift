#if DEBUG
import SwiftUI
import SwiftData
import LiftCore

/// Screenshot fixtures for the 27 design frames (AC 24). DEBUG builds only:
/// selected with `-LiftFixture <frame>`, backed by an in-memory store and a
/// throwaway defaults suite, so the shipped app never contains demo data.
enum Fixtures {
    static let frames: [String] = {
        var all = baseFrames
        for extra in [platesFrames, redesignFrames, equipmentFrames, startSideFrames, FoodFixtures.frames, coachFrames] { all += extra }
        return all
    }()

    static let baseFrames = [
        "01-log-empty", "01i-log-empty-fallback", "01j-log-empty-reduce-motion", "01b-log-active", "01c-target-hit", "01d-stale-saved-toast",
        "03-workout", "04-rest", "05-set-editor", "06-pr-banner", "07-finish", "08-exercise",
        "10-history", "11-settings", "12-history-empty", "13-first-workout", "14-health-error", "15-restoring",
        "16-exercise-empty", "18a-picker-empty", "18a2-picker-empty-scrolled", "18a3-picker-empty-all", "18b-picker-bench", "18c-picker-rdl", "18d-picker-zzqx", "18e-picker-press",
        "18f-picker-squat", "18g-picker-deadlift", "18h-picker-pull-up", "18i-picker-db-incline", "18j-picker-benhc", "18k-picker-pull-ups", "19-reorder",
        "24a-media-video", "24a-media-video-scrolled", "24b-media-stills", "24c-media-reduce-motion", "24d-media-loading", "24e-media-none", "24i-media-clips-unavailable",
        "24f-media-video-r18", "24g-media-video-r17",
        "cv-hero-squat", "cv-viewer-squat", "cv-unavailable",
        "25-finish-sets-left", "26-discard-toast",
        "01e-log-pullup", "01f-log-pullup-belt", "01g-pullup-belt-hit",
        "05b-set-editor-bodyweight", "05c-set-editor-add-weight",
        "07b-finish-pullup", "08b-exercise-pullup", "08c-exercise-bench-range", "08d-exercise-pendulum-range",
        "10b-history-pullup", "10c-history-pullup-belt",
    ]

    /// Per-exercise equipment (plate-loaded, pin-stack, fixed) and the same-day-type Finish comparison
    /// (scripts/equipment-screenshots.sh).
    static let equipmentFrames = ["eq01-equipment-picker", "eq02-editor-plate-two", "eq03-editor-plate-one", "eq04-editor-pin-stack",
                                  "eq05-finish-legs", "eq06-finish-first-of-type", "eq07-exercise-settings"]

    /// One arm at a time and Start side (scripts/start-side-screenshots.sh).
    static let startSideFrames = ["ss01-start-side-setting", "ss02-start-side-prompt", "ss03-start-side-off", "ss04-start-side-history"]

    /// Coach prototype (scripts/coach-screenshots.sh). co-00 uses the real
    /// availability gate (no Coach tab on a simulator); the rest use the
    /// mocked CoachExample and say so on screen. co-03 is the real safety guard.
    static let coachFrames = ["co-00-hidden", "co-01-empty", "co-02-example", "co-03-referral", "co-04-thinking"]

    /// Build 8: stack Plates load mode (scripts/plates-screenshots.sh).
    static let platesFrames = ["p01-log-plates", "p02-log-plates-empty", "p03-set-editor-plates", "p03b-set-editor-weight", "p04-log-plates-large",
                               "p05-log-plates-long-name", "p06-exercise-plates", "p07-history-plates"]
    static let longPlatesID = "standing-low-pulley-one-arm-triceps-extension"

    /// Redesign v2 review frames (scripts/redesign-screenshots.sh).
    static let redesignFrames = ["05d-set-editor-heavy", "04b-rest-full", "04c-rest-food", "24h-clip-credit", "11b-acknowledgements",
                                 "01h-log-home", "10d-history-detail", "11c-settings-food", "17-exercise-empty", "24i-media-clips-unavailable"]

    /// Screen-recording starts (AC 61), not design frames.
    static let recordings = ["rec-pr"]

    /// Picker frames (§10.8): the query typed when the sheet opens.
    static var pickerQuery: String? {
        switch requested {
        case "18b-picker-bench": return "bench"
        case "18c-picker-rdl": return "rdl"
        case "18d-picker-zzqx": return "zzqx"
        case "18e-picker-press": return "press"
        case "18f-picker-squat": return "squat"
        case "18g-picker-deadlift": return "deadlift"
        case "18h-picker-pull-up": return "pull up"
        case "18i-picker-db-incline": return "db incline"
        case "18j-picker-benhc": return "benhc"
        case "18k-picker-pull-ups": return "Pull Ups"
        default: return nil
        }
    }
    static var isPicker: Bool { requested?.hasPrefix("18") == true }

    enum MediaMode { case normal, hidden, reduceMotion, loading, clipsUnavailable }

    /// 08 matches the no-media layout; 24c/24d force their states.
    static var mediaMode: MediaMode {
        switch requested {
        case "24c-media-reduce-motion": return .reduceMotion
        case "24d-media-loading": return .loading
        case "24i-media-clips-unavailable", "cv-unavailable": return .clipsUnavailable
        default: return .normal
        }
    }

    /// `-LiftScrollEnd`: scroll views open at their end (B2 QA frames).
    static let scrollEnd: Bool = ProcessInfo.processInfo.arguments.contains("-LiftScrollEnd")

    static let requested: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-LiftFixture"), i + 1 < args.count,
              frames.contains(args[i + 1]) || recordings.contains(args[i + 1]) || LiveActivityGallery.names.contains(args[i + 1]) else { return nil }
        return args[i + 1]
    }()

    /// Objects the root needs to show a frame.
    @MainActor static var workout: Workout?
    @MainActor static var exercise: Exercise?

    @MainActor
    static func make(_ frame: String) -> (ModelContainer, AppSettings) {
        let suite = "lift.fixtures"
        UserDefaults().removePersistentDomain(forName: suite)
        let defaults = UserDefaults(suiteName: suite)!
        let settings = AppSettings(defaults: defaults)
        settings.unit = .lb
        let container = LiftStore.makeContainer(inMemory: true)
        let b = Builder(context: container.mainContext, settings: settings)

        switch frame {
        case _ where frame.hasPrefix("fl-"):
            FoodFixtures.seed(container.mainContext, settings: settings)
            if frame == "fl-16-log" {
                // Log with today's meals saved: still no protein, meals or mic (AC 124).
                b.history(weeks: 3)
                workout = b.active(["bench-press", "barbell-shoulder-press"], doneSets: 1)
            }
        case "01-log-empty", "01i-log-empty-fallback", "01j-log-empty-reduce-motion", "12-history-empty":
            break
        case "13-first-workout":
            // Nothing in history: no Last line, "First time. Log what you do."
            workout = b.active(["bench-press", "barbell-shoulder-press"], doneSets: 0)
        case "eq06-finish-first-of-type":
            // Push and pull days only, then today's legs: nothing of its own kind to compare with.
            let cal = Calendar.current
            b.session(Builder.push, at: cal.date(byAdding: .day, value: -3, to: Date())!, bump: -5)
            b.session(Builder.pull, at: cal.date(byAdding: .day, value: -1, to: Date())!, bump: -5)
            workout = b.active(Builder.legs, doneSets: .max, asLastTime: false)
        default:
            b.history(weeks: 3)
            if Fixtures.isPicker {
                // One shared history for every 18x shot (qa-search Nit 2): 3 weeks of
                // push/pull/legs plus Seated Dumbbell Press 4 times, so "press" floats it first.
                let cal = Calendar.current
                for d in [12, 9, 5, 2] { b.session(["seated-dumbbell-press"], at: cal.date(byAdding: .day, value: -d, to: Date())!, bump: 0) }
            }
            switch frame {
            case _ where Fixtures.startSideFrames.contains(frame):
                // Ben's examples: Cable Lateral Raise (Alternate; last time started
                // on the right, so today says left) and Cable Crossover (Off).
                let cal = Calendar.current
                if let lat = b.exercise("cable-lateral-raise"), let fly = b.exercise("cable-crossover") {
                    lat.oneArmAtATime = true
                    lat.startSideMode = .alternate
                    fly.oneArmAtATime = true
                    let older = b.session(["cable-lateral-raise"], at: cal.date(byAdding: .day, value: -7, to: Date())!, bump: 0)
                    LiftStore.setStartSide(.left, for: lat, in: older, context: b.context)
                    let last = b.session(["cable-lateral-raise", "cable-crossover"], at: cal.date(byAdding: .day, value: -3, to: Date())!, bump: 0)
                    LiftStore.setStartSide(.right, for: lat, in: last, context: b.context)
                    LiftStore.setStartSide(.left, for: fly, in: last, context: b.context)
                    // ss03: the same exercises with Start side Off (the default).
                    if frame == "ss03-start-side-off" { lat.startSideMode = .off }
                    if frame == "ss01-start-side-setting" {
                        exercise = lat
                    } else if frame == "ss04-start-side-history" {
                        exercise = lat
                    } else {
                        workout = b.active(["cable-lateral-raise", "cable-crossover"], doneSets: 0)
                    }
                }
            case "eq01-equipment-picker", "eq07-exercise-settings":
                if let ex = b.exercise("leg-press") { ex.loadPoints = 2 }
                exercise = b.exercise("leg-press")
            case "eq02-editor-plate-two", "eq03-editor-plate-one":
                // Leg press opens as plate-loaded. 315 lb on two points is 45 + 45 + 45 + 10 + 10 + 2.5 a side;
                // 225 lb on one peg is five 45s.
                let one = frame == "eq03-editor-plate-one"
                b.exercise("leg-press")?.loadPoints = one ? 1 : 2
                let w = b.active(["leg-press", "leg-curl"], doneSets: 0)
                if let open = w.groups.first?.sets.first(where: { !$0.isDone }) { open.weight = one ? 225 : 315; open.reps = 10 }
                workout = w
            case "eq04-editor-pin-stack":
                let w = b.active(["leg-curl", "leg-press"], doneSets: 0)
                workout = w
            case "eq05-finish-legs":
                // Ben's case: legs today, a pull day yesterday. The comparison must skip the pull day.
                let cal = Calendar.current
                b.session(Builder.pull, at: cal.date(byAdding: .hour, value: -20, to: Date())!, bump: -5)
                workout = b.active(Builder.legs, doneSets: .max, asLastTime: false)
            case "01b-log-active":
                workout = b.active(["bench-press", "barbell-shoulder-press"], doneSets: 1)
            case "01c-target-hit":
                // AC 66: bench set 1 logged at the target, so Beat it reads hit.
                workout = b.active(["bench-press", "barbell-shoulder-press"], doneSets: 1, asLastTime: false)
            case "01d-stale-saved-toast":
                // AC 67: a workout last logged 3.5 h ago; launch auto-finishes it
                // (RootView.refreshLog) and shows the Saved toast on a fresh Log.
                let w = b.active(Builder.push, doneSets: 6)
                let start = Date().addingTimeInterval(-4.5 * 3600)
                w.startedAt = start
                for (i, s) in w.doneSets.enumerated() { s.doneAt = start.addingTimeInterval(Double(i + 1) * 180) }
            case "03-workout", "04-rest", "05-set-editor", "19-reorder", "04b-rest-full", "04c-rest-food":
                workout = b.active(Builder.push, doneSets: 2)
            case "06-pr-banner":
                workout = b.active(Builder.push, doneSets: 2, topSet: (205, 5))
            case "07-finish":
                workout = b.finishedToday(topSet: (205, 5))
            case "rec-pr":
                // Bench set 3 is a best, set 4 (added here) becomes a second bench
                // best within 4 s via the editor (replace in place), then the next
                // exercise's first set is a third best left to auto-dismiss.
                let w = b.active(Builder.push, doneSets: 2)
                if let bench = w.groups.first?.exercise { _ = LiftStore.addSet(to: bench, in: w, context: b.context) }
                let open = w.groups.flatMap(\.sets).filter { !$0.isDone }
                if open.count > 2 {
                    open[0].weight = 215; open[0].reps = 5
                    open[2].weight = max(open[2].weight, 95) + 40; open[2].reps = 6
                }
                workout = w
            case "25-finish-sets-left":
                workout = b.active(Builder.push, doneSets: 11)
            case "26-discard-toast":
                // After Discard: a fresh Log with the Undo toast.
                break
            case "24a-media-video", "24a-media-video-scrolled", "24c-media-reduce-motion", "24d-media-loading", "24i-media-clips-unavailable", "24h-clip-credit", "cv-unavailable":
                // Reduce Motion matters for video: End still, "▶ Play" pill, no autoplay.
                // 24d forces MediaStore .downloading (hero frame + "Downloading form clips").
                // bench-press is a Grok Imagine clip (C2PA kept; "Created with Grok" in the viewer).
                // cv-unavailable is that clip with packs forced off, and the quiet line showing.
                exercise = b.exercise("bench-press")
            case "cv-hero-squat", "cv-viewer-squat":
                // Bundled CC0 clip, so the viewer and the hero can be compared with bench press.
                exercise = b.exercise("barbell-squat")
            case "24f-media-video-r18":
                // Build 4 QA: a Round 18 CDO-final clip (Upright Cable Row).
                exercise = b.exercise("upright-cable-row")
            case "24g-media-video-r17":
                // Build 4 QA: a Round 17 CDO-final clip (Dumbbell Upright Row).
                exercise = b.exercise("dumbbell-upright-row")
            case "24b-media-stills":
                // Keep a stills-only library row so this frame does not pick up a video.
                // dips is already in the push history fixture (and is not a bundled video).
                exercise = b.exercise("dips")
            case "24e-media-none":
                // No mediaRef: header collapses. triceps-pushdown now has a video.
                let cal = Calendar.current
                for d in [12, 9, 5, 2] { b.session(["pendulum-row"], at: cal.date(byAdding: .day, value: -d, to: Date())!, bump: 0) }
                exercise = b.exercise("pendulum-row")
            case "08-exercise":
                exercise = b.exercise("bench-press")
            case "17-exercise-empty":
                // Frame 17: no media, never logged. The mock's Towel Wring has a CC0 stills
                // pair in the library (still:towel-wring), so it gets a hero; Standing Towel
                // Triceps Extension has no media and shows the compact header.
                exercise = b.exercise("standing-towel-triceps-extension")
                exercise.map { b.clearHistory($0) }
            case "16-exercise-empty":
                exercise = b.exercise("side-lateral-raise")
                exercise.map { b.clearHistory($0) }
            case "01e-log-pullup", "05b-set-editor-bodyweight":
                workout = b.active(["pullups", "bent-over-row"], doneSets: 0)
            case "01f-log-pullup-belt", "05c-set-editor-add-weight":
                b.beltPullUps(daysAgo: 3)
                workout = b.active(["pullups", "bent-over-row"], doneSets: 0)
            case "01g-pullup-belt-hit":
                // Last was 25 lb × 10 at a goal of 10, so Beat it is BW + 30 lb × 8.
                b.beltPullUps(daysAgo: 3, reps: 10)
                workout = b.active(["pullups"], doneSets: 0)
            case "07b-finish-pullup":
                workout = b.finishedPullUps()
            case "08b-exercise-pullup":
                b.beltPullUps(daysAgo: 2, reps: 8)
                exercise = b.exercise("pullups")
            case "08c-exercise-bench-range":
                exercise = b.exercise("bench-press")
            case "08d-exercise-pendulum-range":
                let cal = Calendar.current
                for d in [12, 9, 5, 2] { b.session(["pendulum-row"], at: cal.date(byAdding: .day, value: -d, to: Date())!, bump: 0) }
                exercise = b.exercise("pendulum-row")
            case "p01-log-plates", "p03-set-editor-plates":
                b.platesHistory("seated-cable-row", daysAgo: [9, 5, 2], count: 7, reps: 10)
                workout = b.active(["seated-cable-row", "bench-press"], doneSets: 0)
            case "p03b-set-editor-weight":
                // Same cable row as p03, logged as weight so CDO can check AX3 in both modes.
                b.weightHistory("seated-cable-row", daysAgo: [9, 5, 2], weight: 80, reps: 10)
                workout = b.active(["seated-cable-row", "bench-press"], doneSets: 0)
            case "p02-log-plates-empty":
                b.platesHistory("seated-cable-row", daysAgo: [], count: 0, reps: 10)
                workout = b.active(["seated-cable-row", "bench-press"], doneSets: 0)
            case "p04-log-plates-large":
                b.platesHistory("seated-cable-row", daysAgo: [9, 5, 2], count: 20, reps: 12)
                workout = b.active(["seated-cable-row", "bench-press"], doneSets: 0)
            case "p05-log-plates-long-name":
                b.platesHistory(Fixtures.longPlatesID, daysAgo: [9, 5, 2], count: 4, reps: 12)
                workout = b.active([Fixtures.longPlatesID, "bench-press"], doneSets: 0)
            case "p06-exercise-plates":
                b.platesHistory("seated-cable-row", daysAgo: [16, 12, 9, 5, 2], count: 7, reps: 10)
                exercise = b.exercise("seated-cable-row")
            case "p07-history-plates":
                workout = b.platesHistory("seated-cable-row", daysAgo: [9, 5, 2], count: 7, reps: 10)
            case "05d-set-editor-heavy":
                // Plate diagram wrap: 675 lb is seven 45s a side (two rows).
                let w = b.active(Builder.pull, doneSets: 1)
                if let open = w.groups.first?.sets.first(where: { !$0.isDone }) { open.weight = 675; open.reps = 1 }
                workout = w
            case "10d-history-detail":
                // Frame 14: the latest push day, opened from History.
                workout = b.latestFinished(containing: "bench-press")
            case "10b-history-pullup":
                workout = b.latestFinished(containing: "pullups")
            case "10c-history-pullup-belt":
                workout = b.beltPullUps(daysAgo: 2, reps: 8)
            case "01h-log-home":
                // The newest history session is ~3 days back, so on a Monday or
                // Tuesday it falls in last week and Log home says "No days trained
                // this week" (UI test, Mon 7 Dec). This frame needs one this week.
                let weekStart = Week.start(of: Date())
                let today = Date().addingTimeInterval(-2 * 3600)
                b.session(Builder.push, at: max(today, weekStart.addingTimeInterval(3600)), bump: 0)
            default: break
            }
        }
        _ = LiftStore.save(b.context)
        return (container, settings)
    }

    /// Debug-only staging data (in memory, never in the shipped app).
    @MainActor
    struct Builder {
        let context: ModelContext
        let settings: AppSettings

        static let push = ["bench-press", "barbell-shoulder-press", "incline-dumbbell-press", "side-lateral-raise", "triceps-pushdown"]
        static let pull = ["deadlift", "pullups", "bent-over-row", "face-pull", "barbell-curl"]
        static let legs = ["barbell-squat", "romanian-deadlift", "leg-press", "leg-curl", "calf-raises"]
        /// Starting weight (lb) and reps per exercise.
        static let base: [String: (Double, Int)] = [
            "bench-press": (185, 8), "barbell-shoulder-press": (115, 8), "incline-dumbbell-press": (60, 10),
            "side-lateral-raise": (20, 12), "triceps-pushdown": (50, 10),
            "deadlift": (315, 5), "pullups": (0, 9), "bent-over-row": (155, 8), "face-pull": (40, 12), "barbell-curl": (70, 9),
            "barbell-squat": (245, 6), "romanian-deadlift": (205, 8), "leg-press": (360, 10), "leg-curl": (90, 10), "calf-raises": (180, 12), "seated-dumbbell-press": (50, 10),
            "pendulum-row": (180, 10), "assisted-pull-up": (40, 8),
            "cable-lateral-raise": (15, 12), "cable-crossover": (25, 12),
        ]

        func exercise(_ id: String) -> Exercise? {
            ExerciseLibrary.bundled.exercise(id).map { LiftStore.exercise(for: $0, context: context) }
        }

        /// Finished sessions, three a week (push, pull, legs), weights climbing 5 lb a week.
        func history(weeks: Int) {
            let cal = Calendar.current
            let now = Date()
            for w in stride(from: weeks, through: 1, by: -1) {
                for (d, day) in [Self.push, Self.pull, Self.legs].enumerated() {
                    let date = cal.date(byAdding: .hour, value: -(24 * (7 * w - 2 * d)) + 2, to: now)!
                    session(day, at: date, bump: Double(-5 * w))
                }
            }
        }

        @discardableResult
        func session(_ ids: [String], at date: Date, bump: Double, topSet: (Double, Int)? = nil, finished: Bool = true) -> Workout {
            let w = Workout(startedAt: date)
            context.insert(w)
            var logged = 0
            for (e, id) in ids.enumerated() {
                guard let ex = exercise(id), let base = Self.base[id] else { continue }
                let reps = [base.1, max(base.1 - 1, 1), max(base.1 - 2, 1)]
                for s in 0..<3 {
                    var weight = base.0 > 0 ? base.0 + bump : 0
                    var r = reps[s]
                    if e == 0, s == 0, let top = topSet { weight = top.0; r = top.1 }
                    let set = SetEntry(order: s, exerciseOrder: e, weight: max(weight, 0), unit: .lb, reps: r, exercise: ex)
                    set.restSeconds = base.1 <= 8 ? 150 : 90
                    set.isDone = true
                    set.doneAt = date.addingTimeInterval(Double(logged + 1) * 150)
                    logged += 1
                    context.insert(set)
                    set.workout = w
                }
            }
            if finished { w.endedAt = date.addingTimeInterval(52 * 60) }
            return w
        }

        /// Today's open log with these exercises added the real way (prefilled
        /// from last time, the top set at the target), `doneSets` ticked.
        /// `asLastTime`: ticked sets repeat last time's numbers (target not hit
        /// yet, so the current exercise shows the bar); false keeps the prefill.
        func active(_ ids: [String], doneSets: Int, topSet: (Double, Int)? = nil, asLastTime: Bool = true) -> Workout {
            let started = Date().addingTimeInterval(-18 * 60 - 42)
            let w = LiftStore.startBlank(at: started, context: context)
            for id in ids {
                guard let ex = exercise(id) else { continue }
                LiftStore.addExercise(ex, to: w, globalUnit: .lb, restDefault: 120, context: context)
            }
            if asLastTime {
                var n = 0
                for g in w.groups {
                    let last = LiftStore.beatIt(for: g.exercise, excluding: w, unit: .lb).last
                    for (j, s) in g.sets.enumerated() {
                        if n < doneSets, j < last.count { s.weight = last[j].weight; s.reps = last[j].reps }
                        n += 1
                    }
                }
            }
            let sets = w.groups.flatMap(\.sets)
            for (i, s) in sets.prefix(doneSets).enumerated() {
                if i == 1, let topSet { s.weight = topSet.0; s.reps = topSet.1 }
                if s.weight == 0, s.exercise?.equipment.allowsZeroWeight == false { s.weight = 135 }
                s.isDone = true
                s.doneAt = started.addingTimeInterval(Double(i + 1) * 180)
            }
            // Same rule the session applies after each logged set (AC 64).
            for g in w.groups { LiftStore.prefill(g.exercise, in: w, globalUnit: .lb) }
            return w
        }


        /// A finished pull-up session with a belt / vest (added load).
        @discardableResult
        func beltPullUps(daysAgo: Int, reps: Int = 8) -> Workout {
            let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!.addingTimeInterval(3 * 3600)
            let w = session(["pullups"], at: date, bump: 0)
            for (i, s) in w.allSets.enumerated() {
                s.weight = 25
                s.reps = max(reps - i, 1)
            }
            return w
        }

        /// Finished sessions of a stack logged as weight in lb (load climbs by 10 lb to `weight`).
        @discardableResult
        func weightHistory(_ id: String, daysAgo: [Int], weight: Double, reps: Int) -> Workout? {
            guard let ex = exercise(id) else { return nil }
            ex.logAsPlates = false
            var latest: Workout?
            for (k, d) in daysAgo.sorted(by: >).enumerated() {
                let date = Calendar.current.date(byAdding: .day, value: -d, to: Date())!.addingTimeInterval(2 * 3600)
                let w = Workout(startedAt: date)
                context.insert(w)
                let load = max(weight - Double(daysAgo.count - 1 - k) * 10, 10)
                for s in 0..<3 {
                    let set = SetEntry(order: s, exerciseOrder: 0, weight: load, unit: .lb, reps: max(reps - s, 1), exercise: ex)
                    set.restSeconds = 90
                    set.isDone = true
                    set.doneAt = date.addingTimeInterval(Double(s + 1) * 150)
                    context.insert(set)
                    set.workout = w
                }
                w.endedAt = date.addingTimeInterval(40 * 60)
                latest = w
            }
            return latest
        }

        /// Finished sessions of a stack logged as plates (count climbs by one pin to `count`).
        @discardableResult
        func platesHistory(_ id: String, daysAgo: [Int], count: Double, reps: Int) -> Workout? {
            guard let ex = exercise(id) else { return nil }
            ex.logAsPlates = true
            var latest: Workout?
            for (k, d) in daysAgo.sorted(by: >).enumerated() {
                let date = Calendar.current.date(byAdding: .day, value: -d, to: Date())!.addingTimeInterval(2 * 3600)
                let w = Workout(startedAt: date)
                context.insert(w)
                let pins = max(count - Double(daysAgo.count - 1 - k), 1)
                for s in 0..<3 {
                    let set = SetEntry(order: s, exerciseOrder: 0, weight: pins, unit: .plates, reps: max(reps - s, 1), exercise: ex)
                    set.restSeconds = 90
                    set.isDone = true
                    set.doneAt = date.addingTimeInterval(Double(s + 1) * 150)
                    context.insert(set)
                    set.workout = w
                }
                w.endedAt = date.addingTimeInterval(40 * 60)
                latest = w
            }
            return latest
        }

        func latestFinished(containing id: String) -> Workout? {
            let all = (try? context.fetch(FetchDescriptor<Workout>())) ?? []
            return all.filter { $0.endedAt != nil && $0.allSets.contains { $0.exercise?.libraryID == id } }
                .max(by: { $0.startedAt < $1.startedAt })
        }

        /// Today's pull-ups, all logged at Bodyweight, hitting the target, left open for Finish.
        func finishedPullUps() -> Workout {
            let w = active(["pullups", "bent-over-row"], doneSets: 0, asLastTime: false)
            if let g = w.groups.first(where: { $0.exercise.libraryID == "pullups" }) {
                for s in g.sets {
                    s.weight = 0
                    s.reps = max(s.reps, 12)
                    s.isDone = true
                    s.doneAt = w.startedAt.addingTimeInterval(120)
                }
            }
            if let g = w.groups.first(where: { $0.exercise.libraryID == "bent-over-row" }) {
                for s in g.sets { s.isDone = true; s.doneAt = w.startedAt.addingTimeInterval(400) }
            }
            return w
        }

        /// Today's push, all logged, top bench set beating its target; left open
        /// so the summary shows before Done, like the real flow.
        func finishedToday(topSet: (Double, Int)?) -> Workout {
            let w = active(Self.push, doneSets: .max, asLastTime: false)
            if let topSet, let first = w.groups.first?.sets.first { first.weight = topSet.0; first.reps = topSet.1 }
            return w
        }

        func clearHistory(_ ex: Exercise) {
            for s in ex.sets ?? [] { context.delete(s) }
        }
    }
}

/// The equipment sheet over an empty canvas, already open.
struct EquipmentSheetFixture: View {
    let exercise: Exercise
    @State private var shown = true
    var body: some View {
        Theme.Colors.bgCanvas.ignoresSafeArea()
            .sheet(isPresented: $shown) { EquipmentSheet(exercise: exercise) }
    }
}

/// Shows one frame. Uses the real views; only the starting state is staged.
struct FixtureRoot: View {
    let frame: String
    @Environment(CloudSyncMonitor.self) private var cloud
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext
    @Namespace private var liftNS

    var body: some View {
        content
            .environment(\.liftNamespace, liftNS)
            // Food frames on RootView use its own (lifted) overlay; one toast, not two.
            .overlay { if !(FoodFixtures.opensFood || frame == "fl-16-log" || frame == "04c-rest-food") { ToastOverlay() } }
            .onAppear {
                if Theme.Motion.slowFactor < 1 {
                    // UIKit transitions (zoom, push, cover) at Slow Animations speed too.
                    // Applied again once the window is key: run2's slow tape opened in 67 ms.
                    let apply = {
                        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                            for w in scene.windows { w.layer.speed = Float(Theme.Motion.slowFactor) }
                        }
                    }
                    apply()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: apply)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: apply)
                }
                if frame == "15-restoring" { cloud.debugSimulateFirstRestore() }
                // Health is written after Done, so its error is a toast on the Log.
                if frame == "26-discard-toast" {
                    // Same call RootView makes on Discard: hidden, then deleted when the toast ends.
                    toasts.show("Workout discarded", undo: {}, onCommit: {})
                }
                FoodFixtures.afterLaunch(context: modelContext, settings: settings, toasts: toasts)
                if frame == "14-health-error" { toasts.show("Couldn't save to Apple Health. Your workout is safe in Lift.", action: "Retry", undo: {}) }
            }
    }

    @ViewBuilder private var content: some View {
        switch frame {
        case "fl-16-log":
            if let w = Fixtures.workout { RootView(workout: w) }
        case _ where FoodFixtures.opensFood: RootView(initialTab: .food)
        case "01b-log-active", "01c-target-hit", "03-workout", "04-rest", "05-set-editor", "05b-set-editor-bodyweight", "05c-set-editor-add-weight", "06-pr-banner", "13-first-workout", "19-reorder", "rec-pr", "01e-log-pullup", "01f-log-pullup-belt", "01g-pullup-belt-hit", "05d-set-editor-heavy", "04b-rest-full", "04c-rest-food",
             "p01-log-plates", "p02-log-plates-empty", "p03-set-editor-plates", "p03b-set-editor-weight", "p04-log-plates-large", "p05-log-plates-long-name",
             "eq02-editor-plate-two", "eq03-editor-plate-one", "eq04-editor-pin-stack",
             "ss02-start-side-prompt", "ss03-start-side-off":
            if let w = Fixtures.workout { RootView(workout: w) }
        case "07-finish", "07b-finish-pullup", "25-finish-sets-left", "eq05-finish-legs", "eq06-finish-first-of-type":
            if let w = Fixtures.workout { FinishView(workout: w, onDone: {}) }
        case "08-exercise", "08b-exercise-pullup", "08c-exercise-bench-range", "08d-exercise-pendulum-range", "16-exercise-empty", "17-exercise-empty", "24a-media-video", "24a-media-video-scrolled", "24b-media-stills", "24c-media-reduce-motion", "24d-media-loading", "24e-media-none", "24i-media-clips-unavailable", "24f-media-video-r18", "24g-media-video-r17", "24h-clip-credit", "cv-hero-squat", "cv-viewer-squat", "cv-unavailable", "p06-exercise-plates":
            // On a push stack, so Back shows as in the real flow (QA 14).
            if let ex = Fixtures.exercise {
                // Initial path: the detail is already on top, with no push
                // animation for the capture to catch mid-way (24e was blank).
                NavigationStack(path: .constant([ex.id])) {
                    Theme.Colors.bgCanvas
                        .navigationTitle(Date().formatted(.dateTime.weekday(.wide)))
                        .navigationDestination(for: UUID.self) { _ in ExerciseDetailView(exercise: ex) }
                }
            }
        case "eq01-equipment-picker", "ss01-start-side-setting":
            if let ex = Fixtures.exercise { EquipmentSheetFixture(exercise: ex) }
        case "eq07-exercise-settings", "ss04-start-side-history":
            if let ex = Fixtures.exercise {
                NavigationStack(path: .constant([ex.id])) {
                    Theme.Colors.bgCanvas
                        .navigationDestination(for: UUID.self) { _ in ExerciseDetailView(exercise: ex) }
                }
            }
        case "10-history", "12-history-empty": RootView(initialTab: .history)
        case "10b-history-pullup", "10c-history-pullup-belt", "10d-history-detail", "p07-history-plates":
            if let w = Fixtures.workout {
                NavigationStack { WorkoutDetailView(workout: w) }
            }

        case "11-settings", "fl-14-settings": SettingsView()
        case "11c-settings-food": SettingsView(scrollTo: "food")   // QA S3: the Food group in frame
        case "11b-acknowledgements":
            // Pushed inside Settings' own stack, so the Back chevron shows (CDO QA, 1727cd1).
            SettingsView(openAt: ["acknowledgements"])

        case _ where Fixtures.isPicker: ExercisePicker(mode: .add) { _ in }
        case _ where CoachExample.isRequested: RootView(initialTab: .coach)
        default: RootView()
        }
    }
}
#endif
