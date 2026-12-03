import SwiftUI
import SwiftData
import LiftCore

/// Finish summary (quick-log §3): targets beaten, volume against the last time
/// you did these same exercises, the Health line, Done.
struct FinishView: View {
    let workout: Workout
    var onDone: () -> Void
    /// "Back to workout": nothing has been saved yet, so this just returns.
    var onBack: () -> Void = {}
    /// Done with nothing logged: nothing is saved and nothing goes to Health.
    var onDiscard: (Workout) -> Void = { _ in }

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL

    @State private var health: HealthLine = .idle
    @State private var noting = false
    @FocusState private var noteFocused: Bool
    @State private var beaten: [Beaten] = []
    @State private var targetCount = 0
    @State private var sharePayload: SharePayload?
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }) private var savedWorkouts: [Workout]
    /// SE / mini class screens (safe-area height under 745 pt; iPhone 16 is ~760): the
    /// layout tightens so every target row ends above the pinned Done (QA, SE finish).
    @State private var shortScreen = false

    /// Health is written at Done (nothing is final before that).
    enum HealthLine: Equatable { case idle, ask, willSave, denied, unavailable }

    struct Beaten: Identifiable {
        /// "Last time 110 × 8 · New best" (QA quick-log 12): New best only for an all-time best.
        var detail: String {
            [lastTop.map { "Last time \($0)" }, isAllTimeBest ? "New best" : nil].compactMap { $0 }.joined(separator: " · ")
        }
        /// "180 lb × 9 · last time 180 lb × 8" (the result never splits).
        var compactDetail: String {
            let result = best.replacingOccurrences(of: " ", with: "\u{00A0}")
            return [result, lastTop.map { "last time \($0)" }].compactMap { $0 }.joined(separator: " · ")
        }
        let id: UUID
        let exercise: Exercise
        let best: String
        /// Last session's top set ("110 × 8"), never the target itself.
        let lastTop: String?
        let isAllTimeBest: Bool
    }

    private var unit: WeightUnit { settings.unit }
    /// Still open until Done.
    private var isPending: Bool { workout.endedAt == nil }
    private var unlogged: Int { workout.allSets.filter { !$0.isDone }.count }
    private var loggedGroups: [(exercise: Exercise, sets: [SetEntry])] {
        workout.groups.compactMap { g in
            let done = g.sets.filter(\.isDone)
            return done.isEmpty ? nil : (g.exercise, done)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.s3) {
                Text(eyebrow).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                Text("\(workout.startedAt.formatted(.dateTime.weekday(.wide))), done.").font(Theme.Fonts.display).foregroundStyle(Theme.Colors.textPrimary)
                lede.font(.body).foregroundStyle(Theme.Colors.textSecondary).fixedSize(horizontal: false, vertical: true)
                // QA S8: the quiet Health link sits with the lede so it's never under Done.
                healthLine
                if isPending, unlogged > 0 {
                    Button("Back to workout", action: onBack)
                        .buttonStyle(TextActionStyle(neutral: true))
                        .frame(minHeight: Theme.Size.hit)
                }

                let bests = beaten.filter(\.isAllTimeBest)
                if !bests.isEmpty, !shortScreen {
                    // AC 150: new bests on accentSoft with accentText, never a second Ember fill.
                    VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                        Label(bests.count == 1 ? "1 new best" : "\(bests.count) new bests", systemImage: "trophy.fill")
                            .font(.headline)
                            .foregroundStyle(Theme.Colors.accentText)
                        // QA S8: the card is a one-line count; each target row says "New best",
                        // so the target list stays above Done.
                    }
                    .padding(Theme.Spacing.s4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.Colors.accentSoft, in: .continuous(Theme.Radius.card))
                    .accessibilityElement(children: .combine)
                    .padding(.top, Theme.Spacing.s3)
                }
                if canShare, !bests.isEmpty, !shortScreen {
                    Button("Share", action: shareCard)
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityHint("Shares an image of this workout")
                        .padding(.top, Theme.Spacing.s3)
                }

                if !beaten.isEmpty {
                    section(shortScreen && !bests.isEmpty ? "Targets beaten · \(bests.count) new best\(bests.count == 1 ? "" : "s")" : "Targets beaten") {
                        // Redesign v2: one orange on Finish (Done), so no bar here.
                        ForEach(Array(beaten.enumerated()), id: \.element.id) { i, b in
                            // QA S8 (1b1e3ca): two single lines per row so five targets clear
                            // Done: the name, then "180 lb × 9 · last time 180 lb × 8". A new
                            // best swaps the tick for a trophy glyph (accentText, not a fill).
                            row(exercise: b.exercise, last: i == beaten.count - 1, compact: true,
                                newBest: b.isAllTimeBest) {
                                Text(b.exercise.name)
                                    .font(.body)
                                    // Two lines at AX sizes (QA: "Side Later…"); one line at default.
                                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            } detail: { b.compactDetail }
                        }
                    }
                }

                if !loggedGroups.isEmpty {
                    section("Volume") {
                        row(last: true) { Text("\(volumeText(workout.volumeKg)) moved").font(.body.monospacedDigit()) } detail: { volumeDetail }
                    }
                }

                if canShare, bests.isEmpty || shortScreen {
                    Button("Share", action: shareCard)
                        .buttonStyle(TextActionStyle(neutral: true))
                        .accessibilityHint("Shares an image of this workout")
                }
                if canShare {
                    Button("Invite a friend", action: shareInvite)
                        .buttonStyle(TextActionStyle(secondary: true))
                }
                if showUsualAsk { usualAsk }

                if shortScreen, !noting {
                    // On a short screen the note link scrolls with the content, so the pinned
                    // bar is only Done and the targets clear it.
                    Button("Add a note") { noting = true; noteFocused = true }
                        .buttonStyle(TextActionStyle(secondary: true))
                        .padding(.top, Theme.Spacing.s2)
                }
                if noting {
                    TextField("Note for this workout", text: Binding(get: { workout.note }, set: { workout.note = $0 }), axis: .vertical)
                        .focused($noteFocused)
                        .frame(minHeight: Theme.Size.hit)
                        .padding(.horizontal, Theme.Spacing.s3)
                        .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.control))
                        .padding(.top, Theme.Spacing.s3)
                }
            }
            .screenMargins()
            // QA S8: a shorter top so five beaten targets clear the pinned Done.
            .padding(.top, shortScreen ? Theme.Spacing.s3 : Theme.Spacing.s4)
            .padding(.bottom, shortScreen ? Theme.Spacing.s3 : Theme.Spacing.s6)
        }
        .background(Theme.Colors.bgCanvas)
        .fixtureScrollEnd()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                // QA S9: leaving sets behind reads as such.
                Button(isPending && unlogged > 0 ? "Finish anyway" : "Done", action: done).buttonStyle(PrimaryButtonStyle())
                if !noting, !shortScreen {
                    Button("Add a note") { noting = true; noteFocused = true }.buttonStyle(TextActionStyle(secondary: true))
                }
            }
            .screenMargins()
            .padding(.top, Theme.Spacing.s3)
            .padding(.bottom, Theme.Spacing.s2)
            .background(alignment: .top) {
                Theme.Colors.bgCanvas
                    .overlay(alignment: .top) { Divider().overlay(Theme.Colors.separator) }
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { shortScreen = geo.size.height < 745 }
                    .onChange(of: geo.size.height) { _, h in shortScreen = h < 745 }
            }
        }
        .onAppear(perform: prepare)
        .sheet(item: $sharePayload) { payload in
            ActivityShareSheet(items: payload.items)
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: Pieces

    private var eyebrow: String {
        "\(minutes) min · \(workout.doneSets.count) sets"
    }

    @ViewBuilder private var lede: some View {
        if isPending, unlogged > 0 {
            // AC 45 copy, exactly.
            Text("\(unlogged) set\(unlogged == 1 ? "" : "s") not logged, so \(unlogged == 1 ? "it won't" : "they won't") be saved. ")
                + Text(workout.doneSets.isEmpty ? "Nothing was ticked yet." : "Everything you ticked is.")
        } else if targetCount == 0 {
            Text("First time on these. Next time, they're your numbers to beat.")
        } else {
            Text("\(beaten.count) of \(targetCount)").fontWeight(.semibold).foregroundColor(Theme.Colors.textPrimary)
                + Text(" targets beaten") + Text(comparison)
        }
    }

    /// Volume of the last session of each of these same exercises.
    private var previousVolumeKg: Double? {
        var total = 0.0, any = false
        for g in loggedGroups {
            let last = LiftStore.lastSessionSets(for: g.exercise, excluding: workout).filter { $0.kind != .warmup }
            if !last.isEmpty { any = true }
            total += last.reduce(0) { $0 + $1.snapshot.volumeKg }
        }
        return any ? total : nil
    }

    /// QA nit 7 / AC 150: the happy-path lede compares with the last time.
    private var comparison: String {
        guard let prev = previousVolumeKg, prev > 0 else { return "." }
        let word = workout.volumeKg >= prev ? "up" : "down"
        return ", \(volumeText(workout.volumeKg)) moved, \(word) from \(volumeNumber(prev)) last time."
    }

    private var volumeDetail: String {
        guard let prev = previousVolumeKg, prev > 0 else { return "First time on these, so this is the number to beat" }
        let word = workout.volumeKg >= prev ? "Up" : "Down"
        return "\(word) from \(volumeNumber(prev)) the last time you did these"
    }

    @ViewBuilder private var healthLine: some View {
        switch health {
        case .willSave:
            Label("Saves to Apple Health when you tap Done", systemImage: "heart").font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
        case .ask:
            HStack(spacing: Theme.Spacing.s4) {
                Button("Save workouts to Apple Health") { Task { await askHealth() } }.buttonStyle(TextActionStyle(neutral: true))
                Button("Not now") { settings.healthEnabled = false; health = .idle }
                    .buttonStyle(TextActionStyle(secondary: true))
            }
        case .denied:
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Text("Apple Health is off for Lift. Turn it on in Settings.").font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                    .frame(minHeight: Theme.Size.hit, alignment: .leading)
            }
        case .idle, .unavailable:
            EmptyView()
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).sectionLabel().padding(.bottom, Theme.Spacing.s2)
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(.horizontal, Theme.Spacing.s4)
                .cardSurface()
        }
        .padding(.top, shortScreen ? Theme.Spacing.s2 : Theme.Spacing.section - Theme.Spacing.s3)
    }

    private func row<Title: View>(exercise: Exercise? = nil, last: Bool = false, compact: Bool = false, newBest: Bool = false,
                                  @ViewBuilder title: () -> Title, detail: () -> String) -> some View {
        HStack(spacing: Theme.Spacing.s3) {
            if let exercise {
                ExerciseThumb(mediaRef: exercise.mediaRef, primary: exercise.primaryMuscles, side: Theme.Size.thumbSmall)
            }
            VStack(alignment: .leading, spacing: 2) {
                title().foregroundStyle(Theme.Colors.textPrimary)
                Text(detail()).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(compact ? 2 : nil).minimumScaleFactor(compact ? 0.85 : 1)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if exercise != nil {
                Spacer(minLength: 0)
                // AC 150: Targets with thumbnail, result and tick.
                Image(systemName: newBest ? "trophy.circle.fill" : "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(newBest ? Theme.Colors.accentText : Theme.Colors.textPrimary)
                    .accessibilityLabel(newBest ? "Target beaten, new best" : "Target beaten")
            }
        }
        .padding(.vertical, compact ? Theme.Spacing.s2 : Theme.Spacing.s3)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.setRow, alignment: .leading)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Theme.Colors.separator).frame(height: 0.5) } }
    }

    // MARK: Logic

    private func prepare() {
        // Gone before the Finish screen lands, never via Rest over (AC 108).
        if !workout.isBackLog { RestActivityController.shared.end() }
        computeBeaten()
        switch settings.healthEnabled {
        case nil: health = HealthService.shared.isAvailable ? .ask : .unavailable
        case true?: health = .willSave
        case false?: health = .idle
        }
    }

    private func computeBeaten() {
        let bestIDs = LiftStore.bestSetIDs(in: workout)
        var out: [Beaten] = []
        var count = 0
        for g in loggedGroups {
            let u = g.exercise.unit(global: unit)
            guard let t = LiftStore.beatIt(for: g.exercise, excluding: workout, unit: u).target else { continue }
            count += 1
            let hits = g.sets.filter { s in
                s.kind != .warmup && Target.isHit(weight: UnitMath.convert(s.weight, from: s.unit, to: u), reps: s.reps, target: t, assisted: g.exercise.loadKind == .assisted)
            }
            guard let best = hits.max(by: { ($0.snapshot.weightKg, $0.reps) < ($1.snapshot.weightKg, $1.reps) }) else { continue }
            let beat = LiftStore.beatIt(for: g.exercise, excluding: workout, unit: u)
            let top = beat.topIndex.map { beat.last[$0] }
            let kind = g.exercise.loadKind
            out.append(Beaten(id: best.id, exercise: g.exercise,
                              best: LoadText.pair(weight: best.weight, unit: best.unit, reps: best.reps, kind: kind),
                              lastTop: top.map { LoadText.pair(weight: $0.weight, unit: u, reps: $0.reps, kind: kind) },
                              isAllTimeBest: bestIDs.contains(best.id)))
        }
        beaten = out
        targetCount = count
    }

    private func askHealth() async {
        let ok = await HealthService.shared.requestAccess()
        settings.healthEnabled = ok
        health = ok ? .willSave : .denied
    }

    /// The only place a workout becomes final.
    private func done() {
        noteFocused = false
        guard !workout.doneSets.isEmpty else {
            onDiscard(workout)
            return
        }
        if isPending { LiftStore.finish(workout, context: context) } else { _ = LiftStore.save(context) }
        TrainingWeekSync.publish(context: context)
        TrainingWeekSync.refreshReminder(settings: settings, context: context)
        HealthSync.saveIfOwned(workout, healthEnabled: settings.healthEnabled, context: context, toasts: toasts)
        onDone()
    }

    private var canShare: Bool { !workout.doneSets.isEmpty }
    private var bestNames: [String] {
        var seen = Set<String>()
        return beaten.filter(\.isAllTimeBest).map(\.exercise.name).filter { seen.insert($0).inserted }
    }
    private var shareModel: ShareCardModel {
        ShareCardModel(weekday: workout.startedAt.formatted(.dateTime.weekday(.wide)),
                       minutes: minutes, sets: workout.doneSets.count,
                       volume: volumeText(workout.volumeKg), bests: bestNames)
    }
    private var minutes: Int {
        let end = workout.endedAt ?? workout.doneSets.compactMap(\.doneAt).max() ?? workout.startedAt
        return max(1, Int((end.timeIntervalSince(workout.startedAt) / 60).rounded()))
    }

    private func shareCard() {
        guard let image = ShareCardRenderer.image(for: shareModel) else {
            toasts.show("Couldn't make that card.")
            return
        }
        sharePayload = SharePayload(items: [image])
    }

    private func shareInvite() {
        sharePayload = SharePayload(items: [LiftInvite.message()])
    }

    /// First saved workout only. The explanation is on the screen; the system
    /// prompt waits until Remind me.
    private var showUsualAsk: Bool {
        !settings.usualReminderAsked && !settings.usualReminderEnabled && isFirstWorkout
    }
    private var isFirstWorkout: Bool {
        !workout.doneSets.isEmpty && savedWorkouts.allSatisfy { $0.id == workout.id }
    }
    private var promptDays: [Int] {
        UsualTraining.promptWeekdays(starts: [workout.startedAt] + savedWorkouts.map(\.startedAt), workoutStart: workout.startedAt)
    }

    private var usualAsk: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
            Text(UsualTraining.promptTitle(weekdays: promptDays))
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.Colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(UsualTraining.explanation)
                .font(.subheadline)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Spacing.s4) {
                Button("Remind me") { acceptReminder() }.buttonStyle(TextActionStyle())
                Button("Not now") { settings.usualReminderAsked = true }.buttonStyle(TextActionStyle(secondary: true))
            }
        }
        .padding(Theme.Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .padding(.top, Theme.Spacing.s3)
    }

    private func acceptReminder() {
        let days = promptDays
        let starts = [workout.startedAt] + savedWorkouts.map(\.startedAt)
        settings.usualReminderAsked = true
        settings.usualReminderEnabled = true
        settings.usualReminderWeekdays = days
        let hour = UsualTraining.reminderHour(starts: starts)
        Task {
            let ok = await UsualReminderScheduler.enable(weekdays: days, hour: hour)
            if !ok {
                settings.usualReminderEnabled = false
                toasts.show("Notifications are off for Lift. Turn them on in Settings.")
            }
        }
    }

    private func volumeNumber(_ kg: Double) -> String {
        Int(UnitMath.convert(kg, from: .kg, to: unit).rounded()).formatted(.number)
    }

    private func volumeText(_ kg: Double) -> String { "\(volumeNumber(kg)) \(unit.symbol)" }
}

private struct SharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// Writes a finished workout to Apple Health after Done. Outlives the summary;
/// a failure is reported in a toast and never affects the saved workout.
@MainActor
enum HealthSync {
    /// Skips a workout the watch ran a session for: the watch saves that one
    /// (with heart rate), so Health gets it exactly once.
    static func saveIfOwned(_ workout: Workout, healthEnabled: Bool?, context: ModelContext, toasts: ToastCenter?) {
        guard HealthOwnership.phoneShouldSave(healthEnabled: healthEnabled, watchRanSession: workout.device == "Watch",
                                              watchSaveFailed: false, alreadySaved: workout.healthKitID != nil) else { return }
        save(workout, context: context, toasts: toasts)
    }

    static func save(_ workout: Workout, context: ModelContext, toasts: ToastCenter?) {
        let start = workout.startedAt, end = workout.endedAt ?? Date(), name = workout.routineName, id = workout.id
        Task { @MainActor in
            switch await HealthService.shared.save(start: start, end: end, routineName: name, workoutID: id) {
            case .saved(let hk):
                workout.healthKitID = hk.uuidString
                _ = LiftStore.save(context)
            case .failed:
                // AC 155 / frame 20: a reason, reassurance, and Retry.
                toasts?.show("Couldn't save to Apple Health. Your workout is safe in Lift.", action: "Retry", undo: {
                    HealthSync.save(workout, context: context, toasts: toasts)
                })
            case .denied:
                toasts?.show("Apple Health is off for Lift. Turn it on in Settings.")
            case .unavailable:
                break
            }
        }
    }
}
