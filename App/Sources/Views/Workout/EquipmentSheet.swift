import SwiftUI
import LiftCore

/// What this exercise is done on: plates on a bar, a plate-loaded machine, a
/// pin stack, a fixed machine… One choice per exercise, kept for every workout.
/// Plate-loaded adds where the plates go (one point or two) and the carriage.
/// Choices apply as you tap, so swiping the sheet away is the way out.
struct EquipmentSheet: View {
    @Bindable var exercise: Exercise
    /// The workout the exercise is in, so unlogged sets follow the change.
    var workout: Workout?
    /// The set open in the editor, if this was opened from there.
    var editing: SetEntry?

    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    private var equipment: Equipment { exercise.equipment }
    private var massUnit: WeightUnit {
        if let u = editing?.unit, u.isMass { return u }
        let u = exercise.unit(global: settings.unit)
        return u.isMass ? u : (settings.unit.isMass ? settings.unit : .lb)
    }
    private var carriage: Double { exercise.resolvedBar(for: massUnit) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.s4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Equipment").font(Theme.Fonts.title).foregroundStyle(Theme.Colors.textPrimary)
                    Text(exercise.name).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                oneArmOptions
                let choices = Equipment.setupChoices(including: equipment)
                VStack(spacing: 0) {
                    ForEach(Array(choices.enumerated()), id: \.element) { i, choice in
                        choiceRow(choice, last: i == choices.count - 1)
                    }
                }
                .padding(.horizontal, Theme.Spacing.s4)
                .cardSurface()

                if equipment.isPlateMachine { plateOptions }
            }
            .padding(.horizontal, Theme.Spacing.s5)
            .padding(.top, Theme.Spacing.s6)
            .padding(.bottom, Theme.Spacing.s5)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.Colors.bgRaised)
        .presentationCornerRadius(Theme.Radius.sheet)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Colors.bgRaised)
    }

    private func choiceRow(_ choice: Equipment, last: Bool) -> some View {
        Button {
            guard choice != equipment else { return }
            Haptics.step()
            LiftStore.setEquipment(exercise, to: choice, in: workout, globalUnit: settings.unit,
                                   settingsBar: settings.plates(for: massUnit).bar, editing: editing)
        } label: {
            HStack(spacing: Theme.Spacing.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.setupLabel).font(.body).foregroundStyle(Theme.Colors.textPrimary)
                    if !choice.setupDetail.isEmpty {
                        Text(choice.setupDetail).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if choice == equipment {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.Colors.accentText)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, Theme.Spacing.s3)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.setRow, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Theme.Colors.separator).frame(height: 0.5) } }
        .accessibilityLabel(choice.setupLabel)
        .accessibilityValue(choice == equipment ? "Selected" : "")
        .accessibilityAddTraits(choice == equipment ? [.isSelected] : [])
    }

    /// One arm at a time, and which side Lift suggests starting on.
    @ViewBuilder private var oneArmOptions: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s3) {
            Toggle(isOn: Binding(get: { exercise.oneArmAtATime }, set: { exercise.oneArmAtATime = $0; Haptics.step() })) {
                Text("One arm at a time").font(.body).foregroundStyle(Theme.Colors.textPrimary)
            }
            .tint(Theme.Colors.success)
            .frame(minHeight: Theme.Size.hit)
            if exercise.oneArmAtATime {
                HStack {
                    Text("Start side").font(.body).foregroundStyle(Theme.Colors.textPrimary)
                    Spacer()
                    Picker("Start side", selection: Binding(get: { exercise.startSideMode }, set: { exercise.startSideMode = $0; Haptics.step() })) {
                        ForEach(StartSideMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
                .frame(minHeight: Theme.Size.hit)
                Text(exercise.startSideMode.detail)
                    .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Theme.Spacing.s4)
        .padding(.vertical, Theme.Spacing.s2)
        .cardSurface()
    }

    @ViewBuilder private var plateOptions: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s3) {
            Text("Plates go on").sectionLabel()
            Picker("Plates go on", selection: Binding(get: { exercise.loadPoints }, set: { exercise.loadPoints = $0; Haptics.step() })) {
                Text(LoadPointsText.title(1)).tag(1)
                Text(LoadPointsText.title(2)).tag(2)
            }
            .pickerStyle(.segmented)
            Text(LoadPointsText.detail(exercise.loadPoints))
                .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("Carriage weight").font(.body).foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Picker("Carriage weight", selection: Binding(get: { carriage }, set: { LiftStore.setCarriage(exercise, $0, unit: massUnit, in: workout, editing: editing) })) {
                    ForEach(BarWeight.carriageOptions(unit: massUnit, including: carriage), id: \.self) { w in
                        Text(w == 0 ? "None" : "\(UnitMath.format(w)) \(massUnit.symbol)").monospacedDigit().tag(w)
                    }
                }
                .pickerStyle(.menu)
            }
            .frame(minHeight: Theme.Size.hit)
            Text("What the empty carriage or sled weighs. It is counted in the total.")
                .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
