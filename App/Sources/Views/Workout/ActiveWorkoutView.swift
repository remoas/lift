import SwiftUI
import SwiftData
import LiftCore

/// The Log tab: today's workout, open from launch. Nothing logged = nothing saved.
struct ActiveWorkoutView: View {
    let workout: Workout
    /// Only for a past workout logged from History (it opens in a cover).
    var onClose: (() -> Void)? = nil
    /// Opens the summary. Nothing is final until Done there.
    var onFinished: (Workout) -> Void
    /// Back to Today with a 5 s Undo; deleted only when the window ends.
    var onDiscard: (Workout) -> Void = { _ in }

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(ToastCenter.self) private var toasts
    @Environment(CloudSyncMonitor.self) private var cloud
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var session: WorkoutSession?
    @State private var editing: SetEntry?
    @State private var picker: ExercisePicker.Mode?
    @State private var showEditToday = false
    @State private var detail: Exercise?
    /// A finished workout opened from the week strip or Today's card.
    @State private var openedWorkout: Workout?
    // PR banner morph state (§8.5): shown copy, its set, and whether it has landed.
    @State private var shownBanner: PRBannerContent?
    @State private var shownSetID: UUID?
    @State private var bannerLanded = false
    /// "New best" + why line, faded in once the number has landed (AC 59 order).
    @State private var bannerCopyIn = false
    /// Exercise whose inline rep-goal stepper is showing.
    @State private var repGoalFor: UUID?
    /// Exercise whose rest picker sheet is open (frame 28).
    @State private var restFor: Exercise?

    var body: some View {
        NavigationStack {
            Group {
                if let session { content(session) } else { Theme.Colors.bgCanvas }
            }
            .background(Theme.Colors.bgCanvas)
            .navigationTitle(axInlineTitle ? "" : (workout.isBackLog
                             ? workout.startedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                             : Date().formatted(.dateTime.weekday(.wide))))
            // QA nit: at accessibility sizes the large title fell half-collapsed under the
            // Dynamic Island, so a workout with exercises uses the inline title there.
            .navigationBarTitleDisplayMode(axInlineTitle ? .inline : .large)
            .toolbar { toolbar }
            .navigationDestination(item: $detail) { ExerciseDetailView(exercise: $0).liftZoomDestination(.exercise($0.id)) }
            .navigationDestination(item: $openedWorkout) { WorkoutDetailView(workout: $0) }
        }
        .sheet(item: $restFor) { ex in
            RestPickerSheet(exercise: ex, current: ex.restSec ?? settings.workingRestSeconds) { session?.setRest(for: ex, seconds: $0) }
                .presentationDetents([.medium])
        }
        .onAppear {
            if session == nil { session = WorkoutSession(workout: workout, context: context, settings: settings) }
            if let session, !workout.isBackLog { RestDock.shared.session = session }
            if let session {
                RestActivityController.shared.logHandler = { session.logFromActivity($0) }
                RestActivityController.shared.sync()
            }
            #if DEBUG
            applyFixture()
            // UI test hook (RemoveExerciseTests): run the real Remove path, toast included.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-LiftTestRemove"), i + 1 < args.count, let session,
               let ex = session.groups.first(where: { $0.exercise.name == args[i + 1] })?.exercise {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { session.remove(ex, toasts: toasts) }
            }
            #endif
        }
        // Flow 3: the editor holds the banner's clock. A best logged from the editor
        // morphs (or replaces in place) once the sheet is gone, so it's seen lifting
        // from the set that earned it.
        .onChange(of: editing) { _, set in if let set { session?.holdBanner(editing: set) } }
        .sheet(item: $editing, onDismiss: {
            session?.resumeBanner()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                guard let session, editing == nil, session.banner != shownBanner || session.bannerSetID != shownSetID else { return }
                bannerChanged(session.banner, setID: session.bannerSetID)
            }
        }) { set in
            if let session {
                SetEditorSheet(entry: set, title: editorTitle(set, session), lastTime: session.previous(for: set).map { WeightText.pair($0.snapshot, in: set.unit, step: set.exercise?.step(for: set.unit) ?? set.unit.defaultStep, kind: set.exercise?.loadKind ?? .loaded) }, noLastText: noLastText(set, session)) {
                    if set.isDone { session.saveEdited(set) } else { session.log(set) }
                }
            }
        }
        .sheet(item: Binding(get: { picker.map(PickerItem.init) }, set: { picker = $0?.mode })) { item in
            ExercisePicker(mode: item.mode) { picked in
                guard let session else { return }
                switch item.mode {
                case .swap(let old): if let new = picked.first { session.swap(old, for: new) }
                default: for ex in picked { session.addExercise(ex) }
                }
            }
        }
        .sheet(isPresented: $showEditToday) {
            if let session { EditTodayView(session: session, onAdd: { showEditToday = false; picker = .add }) }
        }
    }

    /// At accessibility sizes the inline title crowded Finish (QA, SE AX), so the nav bar is
    /// empty and the weekday moves into the "Sunday · Started …" line under it.
    private var axInlineTitle: Bool { typeSize.isAccessibilitySize && !(session?.groups.isEmpty ?? true) }

    #if DEBUG
    private func applyFixture() {
        guard let frame = Fixtures.requested, let session else { return }
        let lastDone = workout.groups.flatMap(\.sets).last { $0.isDone }
        switch frame {
        case "04-rest", "04c-rest-food": if let lastDone { session.startRest(after: lastDone) }
        case "04b-rest-full":
            if let lastDone { session.startRest(after: lastDone) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { RestDock.shared.open() }
        case "05-set-editor": editing = session.currentSet
        case "05b-set-editor-bodyweight", "05c-set-editor-add-weight", "05d-set-editor-heavy", "p03-set-editor-plates", "p03b-set-editor-weight",
             "eq02-editor-plate-two", "eq03-editor-plate-one", "eq04-editor-pin-stack": editing = session.currentSet
        case "06-pr-banner": if let lastDone { session.refreshBests(); session.debugShowBanner(for: lastDone) }
        case "19-reorder": showEditToday = true
        default: break
        }
    }
    #endif

    // MARK: Content

    private func content(_ session: WorkoutSession) -> some View {
        ScrollViewReader { proxy in
        ZStack(alignment: .top) {
            List {
                if session.groups.isEmpty {
                    Section {
                        if workout.isBackLog {
                            Button("Add exercise") { picker = .add }.buttonStyle(PrimaryButtonStyle())
                                .padding(.top, Theme.Spacing.s3)
                        } else {
                            // Redesign v2 AC 143: week strip, last session, recents.
                            LogHome(session: session, onAdd: { picker = .add }, onOpenWorkout: { openedWorkout = $0 })
                        }
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.Colors.bgCanvas)
                } else if !workout.isBackLog, let started = session.startedClock {
                    Section {
                        // "Started 6:42 · 18 min", tucked under the title (QA quick-log 18, redesign v2).
                        TimelineView(.periodic(from: .now, by: 15)) { ctx in
                            let minutes = max(0, Int(ctx.date.timeIntervalSince(started) / 60))
                            let clock = started.formatted(date: .omitted, time: .shortened)
                            Text((axInlineTitle ? "\(Date().formatted(.dateTime.weekday(.wide))) · " : "") + "Started \(clock) · \(minutes) min")
                                .font(Theme.Fonts.caption.monospacedDigit()).foregroundStyle(Theme.Colors.textSecondary)
                                .accessibilityLabel("Started \(clock), \(minutes) minutes")
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.s5, bottom: 0, trailing: Theme.Spacing.s5))
                    }
                    .listSectionSpacing(0)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.Colors.bgCanvas)
                }
                ForEach(session.groups, id: \.exercise.id) { group in
                    exerciseSection(group.exercise, sets: group.sets, session: session)
                }
                if !session.groups.isEmpty {
                    Section {
                        Button("Add exercise") { picker = .add }.buttonStyle(QuietActionStyle())
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.Colors.bgCanvas)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // QA B2: room under the last row so Add set and the last set clear the
            // tab bar and rest accessory, and the current set is scrolled clear of
            // them when the workout opens or moves on (any Dynamic Type size).
            .clearsBottomChrome()
            .onAppear { if !FixtureScrollEnd.active { revealCurrent(session, proxy, animated: false) } }
            .onChange(of: session.currentSet?.id) { _, _ in revealCurrent(session, proxy, animated: true) }
            // Today's rest docks at the root (RestDock, redesign v2); a past workout
            // logged from History sits in a cover over the tabs, so it keeps its own.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if workout.isBackLog, session.rest != nil || session.restDoneText != nil {
                    RestDockBar(session: session, opensFull: false)
                        .padding(.horizontal, Theme.Spacing.s3)
                        .padding(.bottom, Theme.Spacing.s2)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(workout.isBackLog ? (reduceMotion ? Theme.Motion.crossfade : Theme.Motion.springBanner) : nil, value: session.rest == nil)
            .overlay(alignment: .top) {
                // Floats under the nav; the rows never move (AC 59).
                if let banner = shownBanner {
                    PRBannerView(content: banner, setID: shownSetID, landed: bannerLanded, copyIn: bannerCopyIn, onTap: {
                        detail = session.bannerExercise
                        session.dismissBanner()
                    }, onDismiss: { session.dismissBanner() })
                    .padding(.top, Theme.Spacing.s2)
                    .transition(.opacity)
                }
            }

        }
        .onChange(of: session.banner) { _, new in
            guard editing == nil else { return }   // shown when the editor closes
            bannerChanged(new, setID: session.bannerSetID)
        }
        .onAppear {
            // A banner set before this view existed (fixtures): show it in place.
            if let b = session.banner, shownBanner == nil {
                shownBanner = b
                shownSetID = session.bannerSetID
                bannerLanded = true
                bannerCopyIn = true
            }
            Task { await MediaStore.prefetch(exercises: session.groups.map(\.exercise)) }
        }
        .onChange(of: session.saveError) { _, err in
            if let err { toasts.show(err); session.saveError = nil }
        }
        }
    }

    /// Minimal scroll (nil anchor) so the current set sits inside the safe area,
    /// which includes the tab bar and the rest accessory; no jump if it already does.
    private func revealCurrent(_ session: WorkoutSession, _ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = session.currentSet?.id, session.groups.count > 0 else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(animated ? 450 : 150))
            // QA nit (AX XL): a minimal scroll left "Started 12:07" half under the
            // Dynamic Island. At accessibility sizes put the current set at the bottom
            // of the visible list instead, so the rows above it fill the screen and
            // the Started line scrolls fully away rather than stopping under the Island.
            let anchor: UnitPoint? = typeSize.isAccessibilitySize ? .bottom : nil
            if animated, !reduceMotion {
                withAnimation(Theme.Motion.crossfade) { proxy.scrollTo(id, anchor: anchor) }
            } else {
                proxy.scrollTo(id, anchor: anchor)
            }
        }
    }

    @ViewBuilder
    private func exerciseSection(_ ex: Exercise, sets: [SetEntry], session: WorkoutSession) -> some View {
        Section {
            header(ex, sets: sets, session: session)
                .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.s4 + Theme.Spacing.s4, bottom: 0, trailing: Theme.Spacing.s4 + Theme.Spacing.s2))
                .listRowSeparator(.hidden)
                .listRowBackground(CardSegment(position: .top))
                .swipeActions(edge: .trailing) {
                    Button("Remove", role: .destructive) { session.remove(ex, toasts: toasts) }
                }
            ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                let model = session.rowModel(for: set, number: index + 1)
                SetRowView(model: model, onValue: { editing = set }, onTick: {
                    if session.tick(set) == .needsEditor { editing = set }
                })
                // Inside the card (16 from the screen edge), the current set's pill keeps 4 pt clear.
                .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.s5, bottom: 0, trailing: Theme.Spacing.s5))
                .alignmentGuide(.listRowSeparatorTrailing) { $0.width - Theme.Spacing.s3 }
                .listRowSeparatorTint(Theme.Colors.separator)
                .listRowBackground(CardSegment(position: .middle))
                .swipeActions(edge: .trailing) {
                    Button("Delete", role: .destructive) { session.deleteSet(set, toasts: toasts) }
                }
                .contextMenu {
                    Picker("Set type", selection: Binding(get: { set.kind }, set: { session.setKind(set, $0) })) {
                        ForEach(SetKind.allCases) { Text($0.label).tag($0) }
                    }
                    Button("Delete set", role: .destructive) { session.deleteSet(set, toasts: toasts) }
                }
            }
            Button("Add set") { session.addSet(to: ex) }
                .buttonStyle(QuietActionStyle())
                .padding(.bottom, Theme.Spacing.s3)
                .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.s4 + Theme.Spacing.s4, bottom: 0, trailing: Theme.Spacing.s4 + Theme.Spacing.s4))
                .listRowSeparator(.hidden)
                .listRowBackground(CardSegment(position: .bottom))
        }
    }

    /// Card header (redesign v2): 52 pt thumbnail, name + •••, the Last line,
    /// then a neutral Beat it chip. No bar here: orange is the current set's.
    private func header(_ ex: Exercise, sets: [SetEntry], session: WorkoutSession) -> some View {
        let rest = sets.first?.restSeconds ?? 120
        let beat = session.beatIt(for: ex)
        let hit = session.targetHit(for: ex)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s3) {
            HStack(alignment: .top, spacing: Theme.Spacing.s3) {
                Button { detail = ex } label: {
                    HStack(alignment: .top, spacing: Theme.Spacing.s3) {
                        ExerciseThumb(mediaRef: ex.mediaRef, primary: ex.primaryMuscles, side: Theme.Size.thumbLarge)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ex.name).font(.headline).foregroundStyle(Theme.Colors.textPrimary)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            if !beat.last.isEmpty {
                                Text(lastLine(beat, unit: session.unit(for: ex), kind: ex.loadKind))
                                    .font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.top, 2)
                    }
                    .liftZoomSource(.exercise(ex.id), radius: Theme.Radius.thumb(Theme.Size.thumbLarge))
                }
                .buttonStyle(.plain)
                .onLongPressGesture { showEditToday = true }
                Spacer(minLength: 0)
                Menu {
                    Button("Swap") { picker = .swap(ex) }
                    Button("Add set") { session.addSet(to: ex) }
                    Button("Rest · \(RestChoices.label(ex.restSec ?? rest))") { restFor = ex }
                    Button("Rep goal · \(ex.repGoal)") { repGoalFor = ex.id }
                    Button("Remove", role: .destructive) { session.remove(ex, toasts: toasts) }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(width: Theme.Size.hit, height: Theme.Size.hit)
                }
                .accessibilityLabel("\(ex.name) options")
            }
            targetLine(beat, ex: ex, unit: session.unit(for: ex), hit: hit)
            if let side = session.startSide(for: ex) {
                StartSideChip(state: side, onSwap: { session.swapStartSide(for: ex) }, onPick: { session.pickStartSide($0, for: ex) })
            }
            if repGoalFor == ex.id {
                HStack {
                    Stepper("Rep goal \(ex.repGoal)", value: Binding(get: { ex.repGoal }, set: { session.setRepGoal(for: ex, $0) }), in: 3...30)
                        .font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                    Button("Done") { repGoalFor = nil }.buttonStyle(QuietActionStyle())
                        .padding(.leading, Theme.Spacing.s3)
                }
            }
        }
        .padding(.top, Theme.Spacing.s4)
        .padding(.bottom, Theme.Spacing.s2)
    }

    /// "Last · Mon · 185×8, 185×7, 185×6" or "Last · Mon · Bodyweight × 12, 10, 9"
    private func lastLine(_ beat: LiftStore.BeatIt, unit: WeightUnit, bodyweight: Bool = false, kind: LoadKind = .loaded) -> String {
        let k: LoadKind = kind != .loaded ? kind : (bodyweight ? .bodyweight : .loaded)
        return BeatItText.last(beat.last, date: beat.lastDate, kind: k, unit: unit) ?? "Last"
    }

    /// Neutral chip: "Beat it  185 × 8" on bgSunken; "Target hit" with a check once beaten.
    @ViewBuilder
    private func targetLine(_ beat: LiftStore.BeatIt, ex: Exercise, unit: WeightUnit, hit: Bool) -> some View {
        if let t = beat.target {
            let number = BeatItText.number(t, bodyweight: ex.loadKind == .bodyweight, kind: ex.loadKind, unit: unit)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s2))
                : AnyLayout(HStackLayout(spacing: Theme.Spacing.s3))
            layout {
                HStack(spacing: Theme.Spacing.s2) {
                    Text("Beat it").foregroundStyle(Theme.Colors.textSecondary)
                    Text(number).fontWeight(.semibold).foregroundStyle(Theme.Colors.textPrimary)
                }
                .font(.subheadline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Theme.Spacing.s3)
                .frame(minHeight: 32)
                .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.control))
                if hit {
                    Label("Target hit", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Beat it, \(number)\(hit ? ", target hit" : "")")
        } else {
            Text("First time. Log what you do.")
                .font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let onClose {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", action: onClose)
            }
        }
        // Nothing to reorder or discard on an empty log (QA quick-log 21).
        if !(session?.groups.isEmpty ?? true) {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("Reorder", systemImage: "arrow.up.arrow.down") { showEditToday = true }
                Divider()
                Button("Discard workout", systemImage: "trash", role: .destructive) { discard() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(width: Theme.Size.hit, height: Theme.Size.hit)
            }
            .tint(Theme.Colors.textSecondary)
            .accessibilityLabel("Workout options")
        }
        }
        // Not .confirmationAction: on iOS 26 that is a prominent (tinted glass) button.
        ToolbarItem(placement: .topBarTrailing) {
            if session?.groups.isEmpty == false {
                // Squint fix L2: Finish is the one Ember control on a workout (Add set,
                // Add exercise and the current set's ring are ink, via QuietActionStyle).
                if #available(iOS 26, *) {
                    Button("Finish") { finish() }
                        .fontWeight(.semibold)
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.Colors.accent)
                } else {
                    Button("Finish") { finish() }
                        .font(.headline)
                        .foregroundStyle(Theme.Colors.onAccent)
                        .padding(.horizontal, Theme.Spacing.s4)
                        .frame(minHeight: 36)
                        .background(Theme.Colors.accent, in: Capsule())
                }
            }
        }
    }

    private func editorTitle(_ set: SetEntry, _ session: WorkoutSession) -> String {
        guard let ex = set.exercise, let sets = session.groups.first(where: { $0.exercise === ex })?.sets,
              let i = sets.firstIndex(where: { $0 === set }) else { return set.exercise?.name ?? "" }
        return "\(ex.name), set \(i + 1)"
    }

    /// N2: "First time" is exercise-level; a later set of a known lift says so plainly.
    private func noLastText(_ set: SetEntry, _ session: WorkoutSession) -> String? {
        guard let ex = set.exercise, !LiftStore.lastSessionSets(for: ex, excluding: session.workout).isEmpty else { return "First time" }
        let n = (session.groups.first(where: { $0.exercise === ex })?.sets.firstIndex(where: { $0 === set }) ?? 0) + 1
        return "No set \(n) last time"
    }

    /// Appear: start on the set's value, then grow into place with springBanner.
    /// Replace: in place, no stack. Dismiss: reverse toward the set, then fade.
    /// Appear: the container and number morph up from the set's value
    /// (springBanner); once landed, "New best" and the why line fade in, then
    /// the bar draws. Replace: in place. Dismiss: copy fades, then the
    /// container goes back to the set row that earned it.
    private func bannerChanged(_ new: PRBannerContent?, setID: UUID?) {
        let slow = Theme.Motion.slowFactor
        if let new {
            if shownBanner != nil {
                // Replace in place (AC 59, §8.5): same card, the number morphs, the why
                // crossfades; no second appear, no stack. The last best wins.
                withAnimation(reduceMotion ? Theme.Motion.fadeReduced : Theme.Motion.springBanner) {
                    shownBanner = new
                    shownSetID = setID
                    bannerLanded = true
                    bannerCopyIn = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42 / slow) {
                    guard shownBanner == new, editing == nil else { return }
                    session?.bannerDidLand()
                }
                return
            }
            if reduceMotion {
                bannerLanded = true
                bannerCopyIn = true
                shownSetID = setID
                withAnimation(Theme.Motion.fadeReduced) { shownBanner = new }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 / slow) {
                    guard shownBanner == new, editing == nil else { return }
                    session?.bannerDidLand()
                }
                return
            }
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                bannerLanded = false
                bannerCopyIn = false
                shownSetID = setID
                shownBanner = new
            }
            DispatchQueue.main.async {
                withAnimation(Theme.Motion.springBanner) { bannerLanded = true }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.34 / slow) {
                guard shownBanner == new else { return }
                withAnimation(Theme.Motion.fadeReduced) { bannerCopyIn = true }
            }
            // Copy in and the bar drawn (~0.74 s): the 4 s clock starts now.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.74 / slow) {
                guard shownBanner == new, editing == nil else { return }
                session?.bannerDidLand()
            }
        } else {
            guard shownBanner != nil else { return }
            if reduceMotion {
                withAnimation(Theme.Motion.fadeReduced) { shownBanner = nil }
                return
            }
            withAnimation(Theme.Motion.fadeReduced) { bannerCopyIn = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 / slow) {
                guard session?.banner == nil else { return }
                withAnimation(Theme.Motion.springBanner) { bannerLanded = false }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.46 / slow) {
                guard session?.banner == nil else { return }
                withAnimation(Theme.Motion.fadeReduced) { shownBanner = nil }
            }
        }
    }

    /// Straight to the summary, no alert. Sets aren't touched until Done.
    private func finish() {
        session?.stopRest()
        session?.save()
        onFinished(workout)
    }

    private func discard() {
        session?.stopRest(endActivity: false)
        session?.save()
        onDiscard(workout)
    }
}


private struct PickerItem: Identifiable {
    let mode: ExercisePicker.Mode
    var id: String {
        switch mode {
        case .add: return "add"
        case .swap(let ex): return "swap-\(ex.id)"
        }
    }
}

/// Reorder (frame 19): native List edit mode, today only.
struct EditTodayView: View {
    let session: WorkoutSession
    var onAdd: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @State private var order: [Exercise] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Drag to reorder.")
                        .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                }
                Section {
                    ForEach(order, id: \.id) { ex in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ex.name).font(.body).foregroundStyle(Theme.Colors.textPrimary)
                            Text(status(ex)).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                        }
                        .frame(minHeight: 60, alignment: .leading)
                    }
                    .onMove { from, to in
                        order.move(fromOffsets: from, toOffset: to)
                        Haptics.step()
                        session.reorder(order)
                    }
                    .onDelete { offsets in
                        for i in offsets { session.remove(order[i], toasts: toasts) }
                        order.remove(atOffsets: offsets)
                    }
                }
                if order.isEmpty {
                    Button("Add exercise", action: onAdd).buttonStyle(TextActionStyle())
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Add", action: onAdd) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) }
            }
            .overlay { ToastOverlay() }
        }
        .presentationDragIndicator(.visible)
        .onAppear { order = session.groups.map(\.exercise) }
        .onChange(of: session.groups.count) { _, _ in order = session.groups.map(\.exercise) }
    }

    private func status(_ ex: Exercise) -> String {
        let sets = session.groups.first { $0.exercise === ex }?.sets ?? []
        let done = sets.filter(\.isDone).count
        let state = done == 0 ? "" : (done == sets.count ? " · done" : " · \(done) done")
        return "\(sets.count) sets\(state)"
    }
}
