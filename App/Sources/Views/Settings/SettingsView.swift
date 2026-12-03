import SwiftUI
import SwiftData
import LiftCore
import FoodCore

/// §3.10 Settings: native inset-grouped list.
struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(CloudSyncMonitor.self) private var cloud
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }) private var finished: [Workout]
    @State private var exportURL: URL?
    @State private var lastGoal: Int?
    @State private var reminderDenied = false
    /// Pushed screens by name, so a fixture can open on Acknowledgements with Back showing.
    @State private var path: [String]

    /// A section id to scroll to on open (fixtures: the Food group, QA S3).
    private let scrollTarget: String?

    init(openAt path: [String] = [], scrollTo: String? = nil) {
        _path = State(initialValue: path)
        scrollTarget = scrollTo
    }

    var body: some View {
        @Bindable var settings = settings
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
            Form {
                Section {
                    Picker("Weights in", selection: $settings.unit) {
                        ForEach(WeightUnit.massUnits) { Text($0.symbol).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle(isOn: $settings.showOtherUnit) { SettingsLabel("Show the other unit too", "arrow.left.arrow.right") }
                } header: { Text("Units").textCase(nil).foregroundStyle(Theme.Colors.textSecondary) } footer: {
                    muted("Each set keeps the unit you logged it in, so switching never changes a record.")
                }

                Section {
                    // AC 156: the plate row is drawn as plates (decorative; the label reads the list).
                    NavigationLink { PlatesEditor(unit: .lb) } label: {
                        PlateRow(title: "Pounds", set: settings.plateSetLb, summary: plateSummary(settings.plateSetLb))
                    }
                    NavigationLink { PlatesEditor(unit: .kg) } label: {
                        PlateRow(title: "Kilograms", set: settings.plateSetKg, summary: plateSummary(settings.plateSetKg))
                    }
                } header: { Text("Bar and plates").textCase(nil).foregroundStyle(Theme.Colors.textSecondary) }

                Section {
                    Toggle(isOn: $settings.autoStartRest) { SettingsLabel("Start rest after each set", "timer") }
                    restStepper("Working sets", value: $settings.workingRestSeconds)
                    restStepper("Warm-up sets", value: $settings.warmupRestSeconds)
                } header: { Text("Rest").textCase(nil).foregroundStyle(Theme.Colors.textSecondary) }

                Section {
                    Stepper(value: $settings.weeklyGoal, in: 1...7) {
                        LabeledContent("Days a week") { muted("\(settings.weeklyGoal)").monospacedDigit() }
                    }
                    .frame(minHeight: Theme.Size.hit)
                    Toggle(isOn: Binding(get: { settings.usualReminderEnabled }, set: { on in
                        setReminder(on)
                    })) { SettingsLabel("Remind me on training days", "bell") }
                } header: { Text("Training").textCase(nil).foregroundStyle(Theme.Colors.textSecondary) } footer: {
                    muted(trainingFooter)
                }

                Section {
                    Toggle(isOn: $settings.celebrateBanner) { SettingsLabel("Banner", "rectangle.topthird.inset.filled") }
                    Toggle(isOn: $settings.celebrateHaptic) { SettingsLabel("Haptic", "iphone.radiowaves.left.and.right") }
                } header: { Text("Celebrate new bests").textCase(nil).foregroundStyle(Theme.Colors.textSecondary) }

                Section {
                    Toggle(isOn: Binding(get: { settings.proteinGoal != nil },
                                                               set: { settings.proteinGoal = $0 ? (lastGoal ?? 150) : nil })) { SettingsLabel("Protein goal", "fork.knife") }
                    if let goal = settings.proteinGoal {
                        Stepper(value: Binding(get: { goal }, set: { settings.proteinGoal = $0; lastGoal = $0 }), in: 20...400, step: 5) {
                            LabeledContent("Goal") { muted("\(goal) g").monospacedDigit() }
                        }
                        .frame(minHeight: Theme.Size.hit)
                    }
                    Toggle(isOn: Binding(get: { settings.mealsToHealth }, set: { on in
                        guard on else { settings.mealsToHealth = false; return }
                        // Asked here, never at the first meal save (AC 131).
                        Task { settings.mealsToHealth = await HealthService.shared.requestFoodAccess() }
                    })) { SettingsLabel("Save meals to Apple Health", "heart") }
                } header: { Text("Food").textCase(nil).id("food") } footer: {
                    Text("Meal numbers are estimates. Protein and calories are saved to Apple Health only when this is on.")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .id("food")

                Section {
                    LabeledContent { muted(healthText) } label: { SettingsLabel("Apple Health", "heart.text.square") }
                    LabeledContent { muted(icloudText).monospacedDigit() } label: { SettingsLabel("iCloud backup", "icloud") }
                    Button { export() } label: { SettingsLabel("Export as CSV", "square.and.arrow.up") }
                        .foregroundStyle(Theme.Colors.textPrimary)
                } header: { Text("Data").textCase(nil).foregroundStyle(Theme.Colors.textSecondary) }

                Section {
                    LabeledContent { muted(version).monospacedDigit() } label: { SettingsLabel("Version", "info.circle") }
                    NavigationLink(value: "acknowledgements") { SettingsLabel("Acknowledgements", "text.book.closed") }
                } header: { Text("About").textCase(nil).foregroundStyle(Theme.Colors.textSecondary) } footer: {
                    muted("Food estimates: \(FoodTable.citation) Public domain (CC0).")
                }
            }
            .tint(Theme.Colors.success)
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.bgSunken)
            .navigationDestination(for: String.self) { name in
                if name == "acknowledgements" { AcknowledgementsView() }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) } }
            #if DEBUG
            .onAppear {
                if FoodFixtures.frame == "fl-14-settings" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        proxy.scrollTo("food", anchor: .center)
                    }
                }
            }
            #endif
            .sheet(item: Binding(get: { exportURL.map(ShareItem.init) }, set: { exportURL = $0?.url })) { item in
                ShareSheet(url: item.url)
            }
            .onAppear {
                guard let scrollTarget else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(200))
                    proxy.scrollTo(scrollTarget, anchor: .top)
                }
            }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var trainingFooter: String {
        if reminderDenied { return "Notifications are off for Lift. Turn them on in Settings." }
        if settings.usualReminderEnabled {
            let names = UsualTraining.list(settings.usualReminderWeekdays)
            if names.isEmpty { return "On. Lift will remind you once a training day repeats." }
            return "On. You usually train on \(names)."
        }
        return "After a quiet week, Log shows one line. The reminder stays off until you ask, and it only lands on days you usually train."
    }

    private func setReminder(_ on: Bool) {
        guard on else {
            settings.usualReminderEnabled = false
            reminderDenied = false
            UsualReminderScheduler.cancel()
            return
        }
        let starts = finished.map(\.startedAt)
        let days = UsualTraining.scheduleWeekdays(starts: starts, fallback: settings.usualReminderWeekdays)
        settings.usualReminderAsked = true
        settings.usualReminderEnabled = true
        settings.usualReminderWeekdays = days
        let hour = UsualTraining.reminderHour(starts: starts)
        Task {
            let ok = await UsualReminderScheduler.enable(weekdays: days, hour: hour)
            if ok {
                reminderDenied = false
            } else {
                settings.usualReminderEnabled = false
                reminderDenied = true
                toasts.show("Notifications are off for Lift. Turn them on in Settings.")
            }
        }
    }

    private func restStepper(_ label: String, value: Binding<Int>) -> some View {
        Stepper(value: value, in: 15...600, step: 15) {
            LabeledContent(label) { muted(RestCountdown.format(TimeInterval(value.wrappedValue))).monospacedDigit() }
        }
        .frame(minHeight: Theme.Size.hit)   // 44 pt rows around the 32 pt system stepper (NIT 23)
    }

    private func plateSummary(_ p: PlateSet) -> String {
        "\(UnitMath.format(p.bar)) bar · " + p.plates.sorted(by: >).map(UnitMath.format).joined(separator: ", ")
    }

    private var healthText: String {
        switch HealthService.shared.status(userEnabled: settings.healthEnabled) {
        case .on: return "On"
        case .denied: return "Off"
        case .notSetUp, .unavailable: return settings.healthEnabled == false ? "Off" : "Not set up"
        }
    }

    private var icloudText: String {
        if FileManager.default.ubiquityIdentityToken == nil { return "Off: workouts stay on this iPhone only" }
        guard let last = cloud.lastSync else { return "On" }
        return "Backed up \(last.formatted(.relative(presentation: .named)))"
    }

    /// Form footers and LabeledContent values default to the system secondary
    /// label (#868589 / #8A8A8E on light, ~3.3:1). textSecondary holds 4.5:1 (QA R2).
    private func muted(_ s: String) -> Text {
        Text(s).foregroundStyle(Theme.Colors.textSecondary)
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }

    private func export() {
        let csv = LiftStore.csv(context)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lift-export-\(Date().formatted(.iso8601.year().month().day())).csv")
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            exportURL = url
        } catch {
            exportURL = nil
        }
    }
}

private struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Bar and plates for one unit: a toggle list plus "Add plate".
struct PlatesEditor: View {
    let unit: WeightUnit
    @Environment(AppSettings.self) private var settings
    @State private var newPlate = ""
    @State private var known: [Double] = []

    private var set: PlateSet { settings.plates(for: unit) }

    var body: some View {
        Form {
            Section {
                Stepper(value: Binding(get: { set.bar }, set: { var s = set; s.bar = $0; settings.setPlates(s) }), in: 0...60, step: unit == .kg ? 2.5 : 5) {
                    LabeledContent("Bar") { Text("\(UnitMath.format(set.bar)) \(unit.symbol)").foregroundStyle(Theme.Colors.textSecondary).monospacedDigit() }
                }
                .frame(minHeight: Theme.Size.hit)
            }
            Section {
                ForEach(known, id: \.self) { plate in
                    Toggle(isOn: Binding(get: { set.plates.contains(plate) }, set: { on in
                        var s = set
                        if on { s.plates.append(plate) } else { s.plates.removeAll { $0 == plate } }
                        s.plates.sort(by: >)
                        settings.setPlates(s)
                    })) {
                        Text("\(UnitMath.format(plate)) \(unit.symbol)").monospacedDigit()
                    }
                }
                HStack {
                    TextField("Add plate", text: $newPlate).keyboardType(.decimalPad)
                    Button("Add") {
                        guard let v = Double(newPlate.replacingOccurrences(of: ",", with: ".")), v > 0 else { return }
                        if !known.contains(v) { known.append(v); known.sort(by: >) }
                        var s = set
                        if !s.plates.contains(v) { s.plates.append(v); s.plates.sort(by: >) }
                        settings.setPlates(s)
                        newPlate = ""
                    }
                }
            } header: { Text("Plates").textCase(nil).foregroundStyle(Theme.Colors.textSecondary) }
        }
        .tint(Theme.Colors.success)
        .navigationTitle(unit == .lb ? "Pounds" : "Kilograms")
        .onAppear {
            known = Array(Set(PlateSet.standard(for: unit).plates + set.plates)).sorted(by: >)
        }
    }
}


/// Settings › Acknowledgements (Ben, 28 Nov 2026, 2:48pm). Names the sources;
/// does not imply xAI, SpaceXSI or Grok endorse Lift.
struct AcknowledgementsView: View {
    var body: some View {
        List {
            Section {
                Text("Some form clips were created with Grok. Other videos are from workout-free-videos (CC0 1.0). Illustrations are from open-exercise-illustrations (CC0 1.0).")
                    .font(.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, Theme.Spacing.s2)
                    .accessibilityLabel("Some form clips were created with Grok. Other videos are from workout-free-videos, CC0 1.0. Illustrations are from open-exercise-illustrations, CC0 1.0.")
            } footer: {
                // textSecondary: the system footer grey was ~3.2:1 on light bgSunken (CDO QA, 1727cd1).
                Text("The Grok line names the tool that made those clips. It does not mean xAI, SpaceXSI or Grok endorse Lift.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.bgSunken)
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
    }
}


/// AC 156: a 28 pt icon tile on bgSunken (no Ember fill on this screen) beside the row title.
struct SettingsLabel: View {
    let title: String
    let symbol: String
    init(_ title: String, _ symbol: String) { self.title = title; self.symbol = symbol }

    var body: some View {
        HStack(spacing: Theme.Spacing.s3) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.Colors.textPrimary)
                .frame(width: 28, height: 28)
                .background(Theme.Colors.bgSunken, in: .continuous(7))
                .accessibilityHidden(true)
            Text(title).foregroundStyle(Theme.Colors.textPrimary)
        }
    }
}

/// "Pounds" with the bar and one of each plate drawn to relative size (AC 156).
private struct PlateRow: View {
    let title: String
    let set: PlateSet
    let summary: String

    var body: some View {
        HStack(spacing: Theme.Spacing.s3) {
            SettingsLabel(title, "scalemass")
            Spacer(minLength: Theme.Spacing.s2)
            let plates = set.plates.sorted(by: >)
            let top = plates.first ?? 1
            HStack(spacing: 2) {
                ForEach(Array(plates.prefix(7).enumerated()), id: \.offset) { _, p in
                    RoundedRectangle.smooth(1.5)
                        .fill(Theme.Colors.textSecondary)
                        .frame(width: 5, height: 10 + 18 * CGFloat(p / top))
                }
                Rectangle().fill(Theme.Colors.textTertiary).frame(width: 18, height: 3)
            }
            .frame(height: 28)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(summary)")
    }
}
