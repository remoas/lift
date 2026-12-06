import SwiftUI
import SwiftData
import LiftCore

/// Three tabs: Log (today's workout, open from launch, no setup ever), Food
/// (today's meals and protein, AC 124) and History. A fourth tab, Coach,
/// exists only where Apple's on-device model is ready; elsewhere it's absent.
/// Finish → summary → Done → a fresh blank Log.
struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab: Tab
    /// Today's open workout, shown in the Log tab.
    @State private var log: Workout?
    @State private var finishing: Workout?
    /// A past workout being logged from History (its own cover, with Close).
    @State private var backLog: Workout?
    @Namespace private var liftNS
    private let dock = RestDock.shared

    /// Re-read on launch and each time the app comes forward (the model can finish downloading).
    @State private var coachVisible = CoachAvailability.isVisible

    enum Tab: Hashable { case log, food, history, coach }

    /// `workout`: DEBUG fixtures pass their own; otherwise the open log is found or made.
    init(initialTab: Tab = .log, workout: Workout? = nil) {
        _tab = State(initialValue: initialTab)
        _log = State(initialValue: workout)
    }

    var body: some View {
        TabView(selection: $tab) {
            Group {
                if let w = log {
                    ActiveWorkoutView(workout: w, onFinished: { finishing = $0 }, onDiscard: discard)
                        .id(w.id)
                } else {
                    Theme.Colors.bgCanvas.ignoresSafeArea()
                }
            }
            .restDockInset()
            // Content keeps the app tint; the TabView's tint is for the selected tab.
            .tint(Theme.Colors.accentText)
            .tabItem { Label("Log", systemImage: "figure.strengthtraining.traditional") }
            .tag(Tab.log)
            FoodView()
                .restDockInset()
                // Content keeps the app tint; the TabView's tint is for the selected tab.
                .tint(Theme.Colors.accentText)
                .tabItem { Label("Food", systemImage: "fork.knife") }
                .tag(Tab.food)
            HistoryView(onGoToLog: { tab = .log }, onOpenWorkout: { backLog = $0 })
                .restDockInset()
                // Content keeps the app tint; the TabView's tint is for the selected tab.
                .tint(Theme.Colors.accentText)
                .tabItem { Label("History", systemImage: "clock.fill") }
                .tag(Tab.history)
            if coachVisible {
                CoachView()
                    .restDockInset()
                    .tint(Theme.Colors.accentText)
                    .tabItem { Label("Coach", systemImage: "bubble.left.and.text.bubble.right.fill") }
                    .tag(Tab.coach)
            }
        }
        // AC 139: the selected tab is an accentText tint (a tint, not a fill).
        .tint(Theme.Colors.accentText)
        .restDockAccessory()
        // Toasts sit above the tab bar; with a rest running, above the dock too (the Food mic is in content).
        .overlay { ToastOverlay(lift: dock.toastClearance) }
        .environment(\.liftNamespace, liftNS)
        .sheet(isPresented: Binding(get: { dock.showFull && dock.isActive && backLog == nil && finishing == nil },
                                    set: { dock.showFull = $0 })) {
            if let session = dock.session {
                RestFullView(session: session)
                    .liftZoomDestination(.rest)
                    .environment(\.liftNamespace, liftNS)
            }
        }
        .onChange(of: dock.isActive) { _, active in if !active { dock.showFull = false } }
        .fullScreenCover(item: $backLog) { workout in
            ActiveWorkoutView(workout: workout,
                              onClose: { backLog = nil },
                              onFinished: { done in
                                  backLog = nil
                                  finishing = done
                              },
                              onDiscard: discard)
                .overlay { ToastOverlay() }
                .environment(\.liftNamespace, liftNS)
        }
        .fullScreenCover(item: $finishing) { workout in
            FinishView(workout: workout,
                       onDone: {
                           finishing = nil
                           if workout.isBackLog { tab = .history } else { refreshLog() }
                       },
                       onBack: {
                           finishing = nil
                           if workout.isBackLog { backLog = workout }
                       },
                       onDiscard: discard)
            .overlay { ToastOverlay() }
            .environment(\.liftNamespace, liftNS)
        }
        .onAppear {
            if log == nil { refreshLog() }
            TrainingWeekSync.publish(context: context)
            TrainingWeekSync.refreshReminder(settings: settings, context: context)
            #if DEBUG
            // Rest dock on Food, under the mic pill, with a toast above both.
            if Fixtures.requested == "04c-rest-food" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    tab = .food
                    toasts.show("Meal saved", undo: {})
                }
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                coachVisible = CoachAvailability.isVisible
                if !coachVisible, tab == .coach { tab = .log }
                refreshLog()
                TrainingWeekSync.publish(context: context)
                TrainingWeekSync.refreshReminder(settings: settings, context: context)
            }
        }
        // The rest Live Activity: a tap that isn't +30s or Skip opens the workout (AC 109).
        .onOpenURL { url in if url.scheme == "lift", url.host == "workout" { tab = .log } }
        .onReceive(NotificationCenter.default.publisher(for: .liftWatchDiscarded)) { note in
            if let fresh = note.object as? Workout, finishing == nil, backLog == nil { log = fresh }
        }
        .onReceive(NotificationCenter.default.publisher(for: .liftWatchFinished)) { note in
            // Finished on the watch: a fresh log here too, with the same toast.
            refreshLog()
            TrainingWeekSync.publish(context: context)
            TrainingWeekSync.refreshReminder(settings: settings, context: context)
            if let saved = note.object as? Workout {
                let day = saved.startedAt.formatted(.dateTime.weekday(.wide))
                toasts.show("Saved \(day)'s workout", action: "View", undo: { tab = .history })
            }
        }
    }

    /// Finds or makes the open log; a workout idle for 3 h is saved (with
    /// Health) and a new blank one opens, with a 5 s "Saved …" toast (AC 67).
    private func refreshLog() {
        guard finishing == nil, backLog == nil else { return }
        #if DEBUG
        if Fixtures.requested != nil, log != nil { return }
        #endif
        let result = LiftStore.openLog(context)
        if log?.id != result.open.id { log = result.open }
        if let saved = result.autoFinished {
            HealthSync.saveIfOwned(saved, healthEnabled: settings.healthEnabled, context: context, toasts: toasts)
            let day = saved.startedAt.formatted(.dateTime.weekday(.wide))
            toasts.show("Saved \(day)'s workout", action: "View", undo: { tab = .history })
        }
    }

    /// Nothing logged: nothing is saved, no toast (AC 63). Otherwise Discard with
    /// a 5 s Undo; deleted when the window ends.
    private func discard(_ workout: Workout) {
        finishing = nil
        backLog = nil
        if !workout.isBackLog { RestActivityController.shared.end() }
        if workout.doneSets.isEmpty {
            context.delete(workout)
            _ = LiftStore.save(context)
            if !workout.isBackLog { log = LiftStore.startBlank(context: context) }
            return
        }
        let replacement: Workout? = workout.isBackLog ? nil : LiftStore.startBlank(context: context)
        if let replacement { log = replacement; tab = .log }
        toasts.show("Workout discarded", undo: {
            if let replacement, replacement.allSets.isEmpty {
                context.delete(replacement)
                _ = LiftStore.save(context)
            }
            if workout.isBackLog { backLog = workout } else { log = workout }
        }, onCommit: {
            context.delete(workout)
            _ = LiftStore.save(context)
        })
    }
}
