import SwiftUI
import LiftCore

/// Set editor: −/+ steppers at the plate step, keypad on tap, no dials.
/// Edits apply live, so swiping the sheet away keeps them without logging.
struct SetEditorSheet: View {
    @Bindable var entry: SetEntry
    let title: String
    let lastTime: String?
    /// Shown when there's no matching set last time: "First time" only for a new
    /// exercise, "No set 4 last time" otherwise, nil for no line (N2).
    var noLastText: String? = "First time"
    var onLog: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    /// Redesign v2: 72 pt rounded heavy at Large, capped so AX sizes keep the steppers on one line.
    @ScaledMetric(relativeTo: .largeTitle) private var heroScaled: CGFloat = 72
    /// CDO M2 (build 8): cap the hero at AX so both stepper rows (load and reps)
    /// sit on screen above the pinned Log set. The rest row can scroll.
    private var heroSize: CGFloat { min(heroScaled, typeSize.isAccessibilitySize ? 56 : 104) }
    @FocusState private var focus: Field?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var weightText = ""
    @State private var repsText = ""
    @State private var addingWeight = false
    @State private var showingEquipment = false

    enum Field { case weight, reps }

    private var exercise: Exercise? { entry.exercise }
    private var step: Double { exercise?.step(for: entry.unit) ?? entry.unit.defaultStep }
    private var loadKind: LoadKind { exercise?.loadKind ?? .loaded }
    private var isBodyweightLike: Bool { loadKind != .loaded }
    private var showWeightField: Bool { !isBodyweightLike || addingWeight || entry.weight > 0 }
    private var addWeightLabel: String {
        if loadChrome.mode.isPlates { return "+ Add plates" }
        return loadKind == .assisted ? "+ Add assistance" : "+ Add weight"
    }
    /// Label, menu and unit from the set on screen. Not the exercise flag:
    /// those two disagree for a logged set, and the screen then mixes them.
    private var loadChrome: StackLoad.Chrome {
        StackLoad.chrome(setUnit: entry.unit, kind: loadKind, showingAddedLoad: showWeightField, unitOverride: exercise?.unitOverride, global: settings.unit)
    }
    private var weightFieldLabel: String { loadChrome.fieldLabel }
    /// A barbell: the bar menu and the plates a side.
    private var usesPlates: Bool { exercise?.equipment.usesPlates == true }
    private var equipment: Equipment { exercise?.equipment ?? .other }
    /// A bar or a plate-loaded machine: the total can't go below the bar or carriage.
    private var loadsPlates: Bool { equipment.loadsPlates }
    /// The equipment button shows on anything loaded; bodyweight lifts keep their own row.
    private var showsSetup: Bool { exercise != nil && !isBodyweightLike }
    private var currentBar: Double {
        exercise?.resolvedBar(for: entry.unit, settingsBar: settings.plates(for: entry.unit).bar)
            ?? settings.plates(for: entry.unit).bar
    }
    private var plateSet: PlateSet { settings.plates(for: entry.unit).withBar(currentBar) }
    private var barOptions: [Double] {
        guard let ex = exercise else { return [] }
        return BarWeight.options(for: ex.equipment, unit: entry.unit, including: currentBar)
    }


    private var ax: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        // QA S12: at accessibility sizes the form scrolls and the steppers stack under the value.
        Group {
            // CDO M2 (build 8): at AX sizes Log set is pinned under the scrolling
            // form, so the primary never falls off screen.
            if ax {
                ScrollView { form.padding(.bottom, Theme.Spacing.s4) }
                    .scrollBounceBehavior(.basedOnSize)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        logButton
                            .padding(.top, Theme.Spacing.s3)
                            .background(Theme.Colors.bgRaised)
                    }
            } else { form }
        }
        .padding(.horizontal, Theme.Spacing.s5)
        .padding(.top, ax ? Theme.Spacing.s7 : Theme.Spacing.s6)
        .padding(.bottom, Theme.Spacing.s4)
        .background(Theme.Colors.bgRaised)
        .presentationCornerRadius(Theme.Radius.sheet)
        // Tall enough for title, units, both steppers, rest and Log set (QA 05).
        .presentationDetents(ax ? [.large] : [.height(760), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Colors.bgRaised)
        .sheet(isPresented: $showingEquipment, onDismiss: syncTexts) {
            if let exercise {
                EquipmentSheet(exercise: exercise, workout: entry.workout, editing: entry)
            }
        }
        .onAppear {
            if let exercise { LiftStore.normalizeLoadMode(exercise) }
            addingWeight = isBodyweightLike && entry.weight > 0
            syncTexts()
            if entry.needsWeight { focus = .weight }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
    }

    /// Value between − and +; at accessibility sizes the value sits above a row of steppers (AC 141).
    @ViewBuilder
    private func stepperRow<V: View>(minus: StepperCircle, plus: StepperCircle, @ViewBuilder value: () -> V) -> some View {
        if ax {
            // QA S12 (1b1e3ca): the pair sits together, centred under the value,
            // so it reads as stacked rather than as − / + flanking the number.
            VStack(spacing: Theme.Spacing.s3) {
                value().frame(maxWidth: .infinity)
                HStack(spacing: Theme.Spacing.s6) { minus; plus }
                    .frame(maxWidth: .infinity)
            }
        } else {
            HStack { minus; Spacer(); value(); Spacer(); plus }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: ax ? Theme.Spacing.s3 : Theme.Spacing.s4) {
            // Title gets the full width; kg|lb sits on the Weight row (QA quick-log 20).
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.Fonts.title).foregroundStyle(Theme.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let meta = lastTime.map({ "Last time \($0)" }) ?? noLastText {
                    Text(meta)
                        .font(Theme.Fonts.secondary)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }

            loadHeader

            if showWeightField {
                stepperRow(minus: StepperCircle(symbol: "minus", label: platesStepLabel(minus: true)) { adjustWeight(-step) },
                           plus: StepperCircle(symbol: "plus", label: platesStepLabel(minus: false)) { adjustWeight(step) }) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s1) {
                        TextField("0", text: $weightText)
                            .keyboardType(loadChrome.mode.isPlates ? .numberPad : .decimalPad)
                            .focused($focus, equals: .weight)
                            .font(Theme.Fonts.numeralHero(heroSize))
                            .multilineTextAlignment(.center)
                            .fixedSize()
                            .theBar()
                            .onChange(of: weightText) { _, new in
                                if let v = Double(new.replacingOccurrences(of: ",", with: ".")), v >= 0 {
                                    entry.weight = v
                                    if v == 0, isBodyweightLike { addingWeight = false }
                                }
                            }
                        Text(loadChrome.unitSymbol).font(.title3).foregroundStyle(Theme.Colors.textSecondary)
                    }
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(LoadText.voiceOver(weight: entry.weight, unit: entry.unit, reps: entry.reps, kind: loadKind))
                    .accessibilityAdjustableAction { dir in adjustWeight(dir == .increment ? step : -step) }
                }
                if isBodyweightLike, entry.weight > 0 {
                    // "Logged as" tile (redesign v2): what the row will say, with a way back to bodyweight.
                    HStack(spacing: Theme.Spacing.s3) {
                        if let exercise {
                            ExerciseThumb(mediaRef: exercise.mediaRef, primary: exercise.primaryMuscles, side: Theme.Size.thumbSmall)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Logged as").font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                            // AC 147: the bar under the value.
                            Text(LoadText.pair(weight: entry.weight, unit: entry.unit, reps: entry.reps, kind: loadKind))
                                .font(.body.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Theme.Colors.textPrimary)
                                .theBar()
                                .padding(.bottom, Theme.Size.bar + 3)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer(minLength: 0)
                        Button("Clear") {
                            entry.weight = 0
                            addingWeight = false
                            focus = nil
                            syncTexts()
                        }
                        .buttonStyle(TextActionStyle(secondary: true))
                        .accessibilityLabel(loadKind == .assisted ? "Clear assistance" : "Clear added weight")
                    }
                    .padding(.horizontal, Theme.Spacing.s4)
                    .padding(.vertical, Theme.Spacing.s2)
                    .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.chip))
                }
            } else {
                // QA B1: one line, scaled to fit; never broken mid-word.
                Text("Bodyweight")
                    .font(Theme.Fonts.numeralHero(heroSize))
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .allowsTightening(true)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Bodyweight")
                Button(addWeightLabel) {
                    addingWeight = true
                    focus = .weight
                }
                .font(.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.hit)
                .accessibilityLabel(addWeightLabel)
            }

            // Default keeps the bar diagram between load and reps. At AX the
            // reps −/+ must stay on screen above Log set, so the bar block
            // (and the rest row) can scroll away below.
            if showsSetup, !ax { setupBlock }

            Text("Reps").sectionLabel()
            stepperRow(minus: StepperCircle(symbol: "minus", label: "Fewer reps") { adjustReps(-1) },
                       plus: StepperCircle(symbol: "plus", label: "More reps") { adjustReps(1) }) {
                TextField("0", text: $repsText)
                    .keyboardType(.numberPad)
                    .focused($focus, equals: .reps)
                    .font(Theme.Fonts.numeralHero(heroSize))
                    .multilineTextAlignment(.center)
                    .fixedSize()
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .onChange(of: repsText) { _, new in
                        if let v = Int(new), v >= 0, v != entry.reps {
                            entry.reps = v
                            entry.repsEdited = true
                        }
                    }
                    .accessibilityLabel("Reps, \(entry.reps)")
                    .accessibilityAdjustableAction { dir in adjustReps(dir == .increment ? 1 : -1) }
            }

            if showsSetup, ax { setupBlock }

            if exercise != nil, entry.kind != .warmup {
                let restLayout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s1)) : AnyLayout(HStackLayout())
                restLayout {
                    Text("Rest for \(exercise?.name ?? "this exercise")").font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !ax { Spacer() }
                    Picker("Rest for \(exercise?.name ?? "this exercise")", selection: restBinding) {
                        ForEach(RestChoices.all(including: restBinding.wrappedValue), id: \.self) {
                            Text(RestChoices.label($0)).tag($0)
                        }
                    }
                    .pickerStyle(.menu)
                    .font(Theme.Fonts.bodyNumber)
                }
                .frame(minHeight: Theme.Size.hit)
            }

            if !ax {
                Spacer(minLength: 0)
                logButton
            }
        }
    }

    /// At AX: label and unit on one row, the menus on the next, so the two
    /// stepper clusters fit above the pinned Log set (CDO M2).
    @ViewBuilder private var loadHeader: some View {
        if ax {
            VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                HStack(alignment: .center, spacing: Theme.Spacing.s3) {
                    Text(weightFieldLabel).sectionLabel().fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if loadChrome.showsMassUnit { unitPicker }
                }
                HStack(spacing: Theme.Spacing.s3) {
                    setTypeMenu
                    if exercise?.equipment.allowsStackPlates == true { loadModeMenu }
                    Spacer(minLength: 0)
                }
            }
        } else {
            HStack(spacing: Theme.Spacing.s3) {
                Text(weightFieldLabel).sectionLabel().fixedSize(horizontal: false, vertical: true)
                Spacer()
                setTypeMenu
                if exercise?.equipment.allowsStackPlates == true { loadModeMenu }
                if loadChrome.showsMassUnit { unitPicker }
            }
        }
    }

    private var setTypeMenu: some View {
        Menu {
            Picker("Set type", selection: $entry.kindRaw) {
                ForEach(SetKind.allCases) { Text($0.label).tag($0.rawValue) }
            }
        } label: {
            Text("\(entry.kind.label) set ▾").font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: Theme.Size.hit)
        }
    }

    private var loadModeMenu: some View {
        // Bool tags (`false` = Weight) check both rows on iOS 17 and 18, and
        // the button can show both words. The tag is the mode enum, inline, so
        // exactly one row matches, and the label is that same mode.
        let mode = loadChrome.mode
        return Menu {
            Picker(selection: loadModeBinding) {
                Text(StackLoadMode.weight.title).tag(StackLoadMode.weight)
                Text(StackLoadMode.plates.title).tag(StackLoadMode.plates)
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text("\(mode.title) ▾")
                .font(.subheadline)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(minHeight: Theme.Size.hit)
        }
        .id(mode)
        .accessibilityLabel(mode.title)
    }

    private var unitPicker: some View {
        Picker("Unit", selection: unitBinding) {
            ForEach(WeightUnit.massUnits) { Text($0.symbol).tag($0) }
        }
        .pickerStyle(.segmented)
        .frame(width: 96)
        .accessibilityLabel("Unit for \(exercise?.name ?? "this exercise")")
    }

    /// Equipment on one line (and the bar, or where the plates go), then the plate
    /// breakdown for a bar or a plate-loaded machine.
    @ViewBuilder private var setupBlock: some View {
        let layout = ax ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: Theme.Spacing.s5))
        layout {
            Button { showingEquipment = true } label: {
                Text("\(equipment.shortSetupLabel) ▾")
                    .font(.subheadline)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(minHeight: Theme.Size.hit)
            }
            .accessibilityLabel("Equipment, \(equipment.setupLabel)")
            if usesPlates { barMenu }
            if equipment.isPlateMachine { pointsMenu }
        }
        .frame(maxWidth: .infinity)

        if loadsPlates, entry.weight > 0, !entry.unit.isPlates {
            plateReadout
        }
    }

    private var barMenu: some View {
        Menu {
            Picker("Bar", selection: barBinding) {
                ForEach(barOptions, id: \.self) { w in
                    Text("\(UnitMath.format(w)) \(entry.unit.symbol)")
                        .monospacedDigit()
                        .tag(w)
                }
            }
        } label: {
            Text("Bar \(UnitMath.format(currentBar)) \(entry.unit.symbol) ▾")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(minHeight: Theme.Size.hit)
        }
        .accessibilityLabel("Bar, \(UnitMath.format(currentBar)) \(entry.unit.symbol)")
    }

    /// Where the plates go on a plate-loaded machine: one peg, or one each side.
    private var pointsMenu: some View {
        let points = exercise?.loadPoints ?? 2
        return Menu {
            Picker("Plates go on", selection: Binding(get: { points }, set: { exercise?.loadPoints = $0 })) {
                Text(LoadPointsText.title(1)).tag(1)
                Text(LoadPointsText.title(2)).tag(2)
            }
        } label: {
            Text("\(LoadPointsText.title(points)) ▾")
                .font(.subheadline)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(minHeight: Theme.Size.hit)
        }
        .accessibilityLabel("Plates go on, \(LoadPointsText.title(points))")
    }

    /// The same drawing and words for the bar and the machine. One load point is
    /// a single peg; two is mirrored like the bar (AC 146: drawn only when exact
    /// and at most 6 a point, otherwise the caption alone).
    private var plateReadout: some View {
        let plates = plateSet
        let points = usesPlates ? 2 : (exercise?.loadPoints ?? 2)
        let load = PlateCalculator.load(target: entry.weight, using: plates, points: points)
        return VStack(spacing: Theme.Spacing.s1) {
            if load.isExact, !load.perSide.isEmpty, load.perSide.count <= WeightText.maxDrawnPlates {
                PlateDiagram(perSide: load.perSide, unit: entry.unit, points: points)
            }
            Text(usesPlates
                 ? WeightText.plateLine(target: entry.weight, plates: plates)
                 : WeightText.machinePlateLine(target: entry.weight, plates: plates, points: points))
                .font(Theme.Fonts.secondary.monospacedDigit())
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }


    private var logButton: some View {
        Button(entry.isDone ? "Save set" : "Log set") {
            focus = nil
            onLog()
            dismiss()
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(entry.reps <= 0)
    }

    /// Rest is the exercise's own: changing it here updates the exercise and
    /// this workout's unlogged sets of it, never other exercises.
    private var restBinding: Binding<Int> {
        Binding(get: { exercise?.restSec ?? entry.restSeconds }, set: { v in
            exercise?.restSec = v
            entry.restSeconds = v
            for s in entry.workout?.allSets ?? [] where s.exercise === exercise && !s.isDone && s.kind != .warmup {
                s.restSeconds = v
            }
        })
    }

    private func platesStepLabel(minus: Bool) -> String {
        if loadChrome.mode.isPlates { return minus ? "Fewer plates" : "More plates" }
        if loadKind == .assisted { return minus ? "Less assistance" : "More assistance" }
        return minus ? "Less weight" : "More weight"
    }

    /// The checkmark, the label and the unit are `entry.unit`. Choosing a row
    /// writes that unit onto this set, logged or not.
    private var loadModeBinding: Binding<StackLoadMode> {
        Binding(get: { loadChrome.mode }, set: { setLoadMode($0) })
    }

    private func setLoadMode(_ mode: StackLoadMode) {
        guard let ex = exercise, mode != loadChrome.mode else { return }
        LiftStore.setLogAsPlates(ex, mode.isPlates, in: entry.workout, globalUnit: settings.unit,
                                 settingsBar: settings.plates(for: settings.unit).bar, editing: entry)
        syncTexts()
    }

    private var unitBinding: Binding<WeightUnit> {
        Binding(get: { entry.unit }, set: { newUnit in
            guard newUnit != entry.unit else { return }
            // Converts the shown value; never rewrites saved sets.
            let converted = UnitMath.convertLoadable(entry.weight, from: entry.unit, to: newUnit, step: newUnit.defaultStep)
            entry.unit = newUnit
            let bar = exercise?.resolvedBar(for: newUnit, settingsBar: settings.plates(for: newUnit).bar) ?? settings.plates(for: newUnit).bar
            entry.weight = BarWeight.floor(converted, bar: bar, usesPlates: loadsPlates)
            exercise?.unitOverride = newUnit == settings.unit ? nil : newUnit
            exercise?.plateStep = nil
            syncTexts()
        })
    }

    /// Picking a bar is per-exercise. If this unlogged set is still just the old bar (or below the new one), it moves with the choice.
    private var barBinding: Binding<Double> {
        Binding(get: { currentBar }, set: { newBar in
            guard let ex = exercise else { return }
            let old = currentBar
            ex.barWeight = newBar
            ex.barUnit = entry.unit
            if !entry.isDone, abs(entry.weight - old) < 0.001 || entry.weight < newBar {
                entry.weight = newBar
            }
            syncTexts()
        })
    }

    private func adjustWeight(_ delta: Double) {
        Haptics.step()
        let raw = max(0, UnitMath.round(entry.weight + delta, toStep: min(step, abs(delta))))
        entry.weight = BarWeight.floor(raw, bar: currentBar, usesPlates: loadsPlates)
        if isBodyweightLike {
            addingWeight = entry.weight > 0 || delta > 0
            if entry.weight == 0 { addingWeight = false }
        }
        syncTexts()
    }

    private func adjustReps(_ delta: Int) {
        Haptics.step()
        let next = max(0, entry.reps + delta)
        if next != entry.reps {
            entry.reps = next
            entry.repsEdited = true
        }
        syncTexts()
    }

    private func syncTexts() {
        weightText = entry.weight > 0 ? UnitMath.format(entry.weight) : ""
        repsText = "\(entry.reps)"
    }
}

/// 64 pt circular stepper; holding repeats at 8 Hz after 0.4 s.
struct StepperCircle: View {
    let symbol: String
    let label: String
    var action: () -> Void
    @State private var repeatTask: Task<Void, Never>?

    var body: some View {
        Image(systemName: symbol)
            .font(.title2.weight(.semibold))
            .foregroundStyle(Theme.Colors.textPrimary)
            .frame(width: Theme.Size.stepper, height: Theme.Size.stepper)
            .background(Theme.Colors.bgSunken, in: Circle())
            .contentShape(Circle())
            .onTapGesture(perform: action)
            .onLongPressGesture(minimumDuration: 0.4, maximumDistance: 30, perform: {}, onPressingChanged: { pressing in
                repeatTask?.cancel()
                guard pressing else { return }
                repeatTask = Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.4))
                    while !Task.isCancelled {
                        action()
                        try? await Task.sleep(for: .milliseconds(125))
                    }
                }
            })
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}
