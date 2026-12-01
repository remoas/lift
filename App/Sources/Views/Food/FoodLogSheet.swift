import SwiftUI
import SwiftData
import FoodCore

/// What the food sheet opens with.
enum FoodSheetMode: Identifiable, Equatable {
    case voice
    case type
    case meal(MealEntry)

    var id: String {
        switch self {
        case .voice: return "voice"
        case .type: return "type"
        case .meal(let m): return "meal-\(m.id)"
        }
    }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// One sheet for the whole flow (spec §3–6): Preparing → Listening → Estimating…
/// → follow-up → This meal → Save, with Type instead from every state.
struct FoodLogSheet: View {
    let mode: FoodSheetMode

    enum Stage: Equatable {
        case preparing(Double)
        case listening
        case estimating
        case followUp
        case parsed
        case type(TypeReason)
        case edit(UUID)
    }
    enum TypeReason: Equatable { case plain, permission, download, heard, noMatch }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppSettings.self) private var settings
    @Environment(ToastCenter.self) private var toasts

    @State private var stage: Stage
    @State private var capture = VoiceCapture()
    @State private var estimator: MealEstimator?
    @State private var estimate: MealEstimate?
    @State private var draft: MealDraft?
    @State private var chosenChip: String?
    @State private var typingAmount = false
    @State private var amountText = ""
    @State private var questionsAsked = 0
    // Type form
    @State private var typedName = ""
    @State private var typedKcal = ""
    @State private var typedProtein = ""
    @State private var estimatingTyped = false
    // Edit form
    @State private var editName = ""
    @State private var editKcal = ""
    @State private var editProtein = ""
    @State private var editNote = ""
    @State private var detent: PresentationDetent = .fraction(0.56)

    init(mode: FoodSheetMode, initialStage: Stage? = nil) {
        self.mode = mode
        let start: Stage
        switch mode {
        case .voice: start = .listening
        case .type: start = .type(.plain)
        case .meal: start = .parsed
        }
        _stage = State(initialValue: initialStage ?? start)
    }

    private var savedMeal: MealEntry? { if case .meal(let m) = mode { return m } else { return nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
                .transition(.opacity)
        }
        .padding(.horizontal, Theme.Spacing.s5)
        .padding(.top, Theme.Spacing.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Colors.bgRaised)
        .animation(reduceMotion ? Theme.Motion.fadeReduced : Theme.Motion.springBanner, value: stage)
        .presentationDetents(detents, selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)  // AC 135: 28 pt sheet top radius
        .presentationBackground(Theme.Colors.bgRaised)  // spec v2: sheets are bgRaised
        .overlay { ToastOverlay() }
        .task { await begin() }
        .onChange(of: capture.phase) { _, phase in follow(phase) }
        .onChange(of: stage) { _, _ in preferLargeDetent() }
        .onAppear { preferLargeDetent() }
        .onDisappear { capture.cancel() }
    }

    /// 0.56 is the listening / follow-up height. Parsed meals with three item
    /// rows need a taller fraction so the last about-line and the pinned USDA
    /// source stay on screen together (QA R1).
    private var detents: Set<PresentationDetent> { [.fraction(0.56), .fraction(0.72), .large] }

    @ViewBuilder private var content: some View {
        switch stage {
        case .preparing(let p): preparing(p)
        case .listening, .estimating: listening
        case .followUp: followUp
        case .parsed: parsed
        case .type(let reason): typeForm(reason)
        case .edit(let id): editItem(id)
        }
    }

    // MARK: Flow

    private func begin() async {
        #if DEBUG
        if FoodFixtures.stage(self) { return }
        #endif
        estimator = await FoodLog.shared.estimator()
        switch mode {
        case .voice: await capture.start()
        case .meal(let m): draft = MealDraft(title: m.title, source: m.source, transcript: m.transcript, items: m.sortedItems.map(ItemDraft.init))
        case .type: break
        }
    }

    private func follow(_ phase: VoiceCapture.Phase) {
        switch phase {
        case .preparing(let p): stage = .preparing(p)
        case .listening: stage = .listening
        case .failed(.permission): stage = .type(.permission)
        case .failed(.download): stage = .type(.download)
        case .failed(.heard), .failed(.unavailable): if stage != .estimating || capture.transcript.isEmpty { stage = .type(.heard) }
        case .idle, .finished: break
        }
    }

    private func stopAndEstimate() {
        stage = .estimating
        Task {
            await capture.stop()
            let text = capture.transcript
            guard !text.isEmpty else { stage = .type(.heard); return }
            let est: MealEstimator
            if let loaded = estimator { est = loaded } else { est = await FoodLog.shared.estimator() }
            estimator = est
            let result = await MealUnderstanding.estimate(text, with: est)
            show(result, transcript: text)
        }
    }

    /// Routes a fresh estimate: nothing matched → type with the transcript (AC 133).
    func show(_ result: MealEstimate, transcript: String, source: String = "voice") {
        estimate = result
        draft = MealDraft(estimate: result, transcript: transcript, source: source)
        estimatingTyped = false
        if !result.hasEstimate {
            typedName = transcript.prefix(1).uppercased() + transcript.dropFirst()
            stage = .type(.noMatch)
        } else if !result.followUps.isEmpty {
            stage = .followUp
        } else {
            stage = .parsed
        }
    }

    private func answer(_ option: FollowUp.Option, _ q: FollowUp) {
        guard let est = estimator, let current = estimate else { return }
        let next = est.apply(option, to: q, in: current)
        estimate = next
        questionsAsked += 1
        let keepEdits = draft
        draft = MealDraft(estimate: next, transcript: keepEdits?.transcript ?? "", source: keepEdits?.source ?? "voice")
        chosenChip = nil
        typingAmount = false
        amountText = ""
        // No third question (AC 128): anything still unclear keeps USDA's default portion.
        if next.followUps.isEmpty || questionsAsked >= MealEstimator.maxFollowUps { stage = .parsed } else { stage = .followUp }
    }

    private func save() {
        guard let draft else { return }
        FoodLog.shared.save(draft, context: context, settings: settings, toasts: toasts)
        dismiss()
    }

    // MARK: Preparing (08)

    private func preparing(_ p: Double) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
            Text("Getting ready to listen").font(Theme.Fonts.title).foregroundStyle(Theme.Colors.textPrimary)
            Text("A one-time speech download. Stays on your iPhone.")
                .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ProgressLine(fraction: p, height: Theme.Size.restLine)
                .padding(.top, Theme.Spacing.s7)
                .accessibilityLabel("Downloading, \(Int(p * 100)) percent")
            Spacer(minLength: Theme.Spacing.s6)
            typeInstead
        }
    }

    // MARK: Listening (02) and Estimating…

    private var listening: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
            Text("Listening").font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
            Text("Stays on your iPhone").font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
            HStack(alignment: .lastTextBaseline, spacing: 1) {
                Text(capture.transcript)
                    .font(.title2)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if stage == .listening {
                    Rectangle().fill(Theme.Colors.textPrimary).frame(width: 2, height: 26).accessibilityHidden(true)
                }
            }
            .padding(.top, Theme.Spacing.s5)
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Spacing.s6)
            VStack(spacing: Theme.Spacing.s4) {
                if stage == .estimating {
                    Text("Estimating…").font(.body).foregroundStyle(Theme.Colors.textSecondary)
                        .frame(height: Theme.Size.stepper)
                } else {
                    Button(action: stopAndEstimate) {
                        Circle()
                            .fill(Theme.Colors.accent)
                            .frame(width: 64, height: 64)
                            .overlay {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Theme.Colors.onAccent)
                                    .frame(width: 22, height: 22)
                            }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop")
                }
                typeInstead
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, Theme.Spacing.s4)
        }
    }

    private var typeInstead: some View {
        Button("Type instead") { capture.cancel(); stage = .type(.plain) }
            .font(.body)
            .foregroundStyle(Theme.Colors.textSecondary)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.hit)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .padding(.bottom, Theme.Spacing.s4)
    }

    // MARK: Follow-up (04)

    @ViewBuilder private var followUp: some View {
        if let q = estimate?.followUps.first {
            VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                let total = min(MealEstimator.maxFollowUps, questionsAsked + (estimate?.followUps.count ?? 1))
                if total > 1 {
                    Text("Question \(questionsAsked + 1) of \(total)")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.Colors.textSecondary)
                }
                Text(q.title).font(Theme.Fonts.title).foregroundStyle(Theme.Colors.textPrimary)
                if let phrase = estimate?.items.first(where: { $0.id == q.itemID })?.spoken.phrase, !phrase.isEmpty {
                    Text("From “\(phrase)”.")
                        .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Theme.Spacing.s2) {
                    ForEach(q.options) { option in
                        let selected = chosenChip == option.label
                        Button {
                            chosenChip = option.label
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { answer(option, q) }
                        } label: {
                            Text(option.label)
                                .font(.body.weight(.medium).monospacedDigit())
                                .foregroundStyle(selected ? Theme.Colors.onAccent : Theme.Colors.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(Rectangle())
                                .background(selected ? Theme.Colors.accent : Theme.Colors.bgSunken, in: .continuous(Theme.Radius.chip))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.top, Theme.Spacing.s4)
                .animation(reduceMotion ? Theme.Motion.fadeReduced : Theme.Motion.springBanner, value: chosenChip)
                Button("Not sure") { answer(q.notSure, q) }
                    .buttonStyle(TextActionStyle(secondary: true))
                    .padding(.top, Theme.Spacing.s2)
                if q.kind == .portion {
                    if typingAmount {
                        HStack(spacing: Theme.Spacing.s3) {
                            TextField("Amount", text: $amountText)
                                .keyboardType(.decimalPad)
                                .font(.body.monospacedDigit())
                                .padding(.horizontal, Theme.Spacing.s4)
                                .frame(minHeight: Theme.Size.hit)
                                .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.control))
                            Text("g").foregroundStyle(Theme.Colors.textSecondary)
                            Button("Use") {
                                if let g = Double(amountText.replacingOccurrences(of: ",", with: ".")), g > 0 {
                                    answer(.init(label: "\(Int(g)) g", grams: g, fdcId: nil), q)
                                }
                            }
                            .buttonStyle(TextActionStyle())
                        }
                    } else {
                        Button("Type an amount") { typingAmount = true }
                            .buttonStyle(TextActionStyle(secondary: true))
                    }
                }
                Spacer(minLength: 0)
                Text("Not sure uses a standard serving, still marked “about”.")
                    .font(.footnote).foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, Theme.Spacing.s4)
            }
        } else {
            parsed
        }
    }

    // MARK: This meal (03) — also a saved meal opened from the Log

    @ViewBuilder private var parsed: some View {
        if let draft {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(savedMeal == nil ? "This meal" : savedMeal!.title)
                            .font(Theme.Fonts.title).foregroundStyle(Theme.Colors.textPrimary)
                        Text(EstimateText.mealTotal(kcal: draft.kcal, protein: draft.protein))
                            .font(Theme.Fonts.title.monospacedDigit()).foregroundStyle(Theme.Colors.textPrimary)
                            .padding(.top, Theme.Spacing.s3)
                            .fixedSize(horizontal: false, vertical: true)
                        if draft.kcal > 0 || draft.protein > 0 {
                            Text(draft.source == "voice" ? EstimateText.caption : EstimateText.typedCaption)
                                .font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                                .padding(.top, Theme.Spacing.s1)
                        }
                        ForEach(draft.items) { item in
                            // Own VStack per row so the about-line can't share a y-band
                            // with the name or the pinned USDA line (QA R1).
                            VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                                itemRow(item)
                                Divider().overlay(Theme.Colors.separator)
                            }
                        }
                        .padding(.top, Theme.Spacing.s4)
                        .padding(.bottom, Theme.Spacing.s3)
                        if let meal = savedMeal {
                            Button("Delete meal") {
                                FoodLog.shared.delete(meal, context: context, toasts: toasts)
                                dismiss()
                            }
                            .font(.body).foregroundStyle(Theme.Colors.danger)
                            .frame(maxWidth: .infinity, minHeight: Theme.Size.hit)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                            .padding(.top, Theme.Spacing.s4)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                // Pinned under the items, above Save, so a 0.56 detent can't hide it (QA S1).
                if draft.hasUSDA {
                    Text(FoodTable.sourceLine)
                        .font(.footnote).foregroundStyle(Theme.Colors.textSecondary)
                        .padding(.top, Theme.Spacing.s3)
                }
                if savedMeal == nil {
                    Button(savedMeal == nil ? "Save meal" : "Save", action: save)
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.vertical, Theme.Spacing.s4)
                }
            }
        }
    }

    private func itemRow(_ item: ItemDraft) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s3) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                Text(item.name).font(.body).foregroundStyle(Theme.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(item.matched || item.edited ? EstimateText.item(kcal: item.kcal, protein: item.protein) : "Not in the food table. Tap Edit to add numbers.")
                    .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Edit") { beginEdit(item) }
                .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                .frame(minWidth: Theme.Size.hit, minHeight: Theme.Size.hit)
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(item.name)")
        }
        .padding(.vertical, Theme.Spacing.s2)
    }

    // MARK: Edit item (06)

    private func beginEdit(_ item: ItemDraft) {
        editName = item.name
        editKcal = item.kcal > 0 ? String(EstimateText.kcal(item.kcal)) : ""
        editProtein = item.protein > 0 ? String(EstimateText.protein(item.protein)) : ""
        editNote = item.note.isEmpty ? item.portionLabel.replacingOccurrences(of: "Quantity not specified", with: "") : item.note
        stage = .edit(item.id)
    }

    @ViewBuilder private func editItem(_ id: UUID) -> some View {
        if let item = draft?.items.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button("Cancel") { stage = .parsed }
                        .foregroundStyle(Theme.Colors.textPrimary).frame(minHeight: Theme.Size.hit).buttonStyle(.plain)
                    Spacer()
                    Text("Edit item").font(.headline).foregroundStyle(Theme.Colors.textPrimary)
                    Spacer()
                    Button("Done") { commitEdit(item) }
                        .font(.headline).foregroundStyle(Theme.Colors.accent).frame(minHeight: Theme.Size.hit).buttonStyle(.plain)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        field("Name") { TextField("Food name", text: $editName).font(.title3.weight(.semibold)) }
                        field("Calories") { numberField($editKcal, unit: "kcal") }
                        field("Protein") { numberField($editProtein, unit: "g") }
                        field("Note") { TextField("Optional", text: $editNote).font(.body) }
                        Text("These are still estimates.")
                            .font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                            .padding(.top, Theme.Spacing.s3)
                        if item.fromUSDA && !numbersChanged(item) {
                            Text(FoodTable.sourceLine).font(.footnote).foregroundStyle(Theme.Colors.textSecondary)
                                .padding(.top, Theme.Spacing.s3)
                        }
                        Button("Delete item") { deleteItem(item) }
                            .font(.body).foregroundStyle(Theme.Colors.danger)
                            .frame(maxWidth: .infinity, minHeight: Theme.Size.hit)
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                            .padding(.top, Theme.Spacing.s4)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(.top, -Theme.Spacing.s3)
        }
    }

    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
            content().foregroundStyle(Theme.Colors.textPrimary).frame(minHeight: 32)
            Divider().overlay(Theme.Colors.separator).padding(.top, Theme.Spacing.s2)
        }
        .padding(.top, Theme.Spacing.s3)
    }

    private func numberField(_ text: Binding<String>, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s1) {
            TextField("0", text: text)
                .keyboardType(.numberPad)
                .font(.title3.weight(.semibold).monospacedDigit())
                .fixedSize()
            Text(unit).font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
            Spacer()
        }
    }

    private func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }

    private func numbersChanged(_ item: ItemDraft) -> Bool {
        let k: Double = number(editKcal) ?? 0
        let p: Double = number(editProtein) ?? 0
        let kcalShown: Int = item.kcal > 0 ? EstimateText.kcal(item.kcal) : 0
        let proteinShown: Int = item.protein > 0 ? EstimateText.protein(item.protein) : 0
        let kcalChanged: Bool = Int(k.rounded()) != kcalShown
        let proteinChanged: Bool = Int(p.rounded()) != proteinShown
        return kcalChanged || proteinChanged
    }

    private func commitEdit(_ item: ItemDraft) {
        guard var d = draft, let i = d.items.firstIndex(where: { $0.id == item.id }) else { stage = .parsed; return }
        let changed = numbersChanged(item)
        d.items[i].name = editName.trimmingCharacters(in: .whitespaces).isEmpty ? item.name : editName
        d.items[i].note = editNote
        if changed {
            d.items[i].kcal = number(editKcal) ?? 0
            d.items[i].protein = number(editProtein) ?? 0
            d.items[i].edited = true
        }
        draft = d
        if let meal = savedMeal, let stored = meal.sortedItems.first(where: { $0.order == i }) {
            stored.name = d.items[i].name
            stored.note = d.items[i].note
            stored.kcal = d.items[i].kcal
            stored.protein = d.items[i].protein
            stored.edited = d.items[i].edited
            FoodLog.shared.edited(meal, context: context)
        }
        stage = .parsed
    }

    private func deleteItem(_ item: ItemDraft) {
        guard var d = draft, let i = d.items.firstIndex(where: { $0.id == item.id }) else { return }
        let removed = d.items.remove(at: i)
        draft = d
        if let meal = savedMeal, let stored = meal.sortedItems.first(where: { $0.order == i }) {
            FoodLog.shared.delete(stored, from: meal, context: context, toasts: toasts)
            for (n, it) in meal.sortedItems.enumerated() { it.order = n }
        } else {
            toasts.show("Item deleted", undo: {
                guard var d = draft else { return }
                d.items.insert(removed, at: min(i, d.items.count))
                draft = d
            })
        }
        stage = .parsed
    }


    private func preferLargeDetent() {
        switch stage {
        case .type(.plain): break
        case .type, .edit: detent = .large
        case .parsed: detent = .fraction(0.72)
        default: break
        }
    }

    // MARK: Type a meal (manual form) and errors (07)

    private func typeForm(_ reason: TypeReason) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                    switch reason {
                    case .plain:
                        Text("Type a meal").font(Theme.Fonts.title).foregroundStyle(Theme.Colors.textPrimary)
                    case .permission:
                        errorHeader("Couldn’t use the mic", "Lift doesn’t have permission to hear you. You can turn this on in Settings, or type the meal instead.")
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(TextActionStyle())
                    case .download:
                        errorHeader("Couldn’t get ready to listen", "Connect to the internet and try again, or type the meal instead.")
                        Button("Try again") { stage = .listening; Task { await capture.start() } }.buttonStyle(TextActionStyle())
                    case .heard:
                        errorHeader("Couldn’t hear that", "Try again, or type the meal instead.")
                        Button("Try again") { stage = .listening; Task { await capture.start() } }.buttonStyle(TextActionStyle())
                    case .noMatch:
                        errorHeader("Not in the food table", "Nothing matched what you said. Add it with your own numbers, or leave them empty.")
                        if let t = draft?.transcript, !t.isEmpty {
                            Text("“\(t)”").font(.body).foregroundStyle(Theme.Colors.textPrimary)
                                .padding(.top, Theme.Spacing.s1)
                        }
                    }
                    VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                        Text("Food").font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                        inputBox("Food name", text: $typedName)
                        HStack(spacing: Theme.Spacing.s3) {
                            VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                                Text("Calories").font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                                inputBox("Optional", text: $typedKcal, keyboard: .numberPad, submit: .next)
                            }
                            VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
                                Text("Protein, g").font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                                inputBox("Optional", text: $typedProtein, keyboard: .numberPad, submit: .done)
                            }
                        }
                        .padding(.top, Theme.Spacing.s2)
                    }
                    .padding(.top, Theme.Spacing.s5)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            Button(estimatingTyped ? "Estimating…" : "Add meal", action: addTyped)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(typedName.trimmingCharacters(in: .whitespaces).isEmpty || estimatingTyped)
                .padding(.top, Theme.Spacing.s5)
                .padding(.bottom, Theme.Spacing.s4)
        }
    }

    private func errorHeader(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
            Text(title).font(Theme.Fonts.title).foregroundStyle(Theme.Colors.textPrimary)
            Text(body).font(.body).foregroundStyle(Theme.Colors.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Prompt in textSecondary so placeholders hold 4.5:1 on bgSunken (QA S10).
    private func inputBox(_ prompt: String, text: Binding<String>, keyboard: UIKeyboardType = .default, submit: SubmitLabel = .next) -> some View {
        TextField("", text: text, prompt: Text(prompt).foregroundStyle(Theme.Colors.textSecondary))
            .keyboardType(keyboard)
            .submitLabel(submit)
            .font(.body.monospacedDigit())
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, Theme.Spacing.s4)
            .frame(minHeight: Theme.Size.hit)
            .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.control))
            .accessibilityLabel(prompt)
    }

    /// Typed figures are stored as entered (AC 132). A name with no numbers is
    /// estimated the same way as a spoken meal, so a typed description is not saved as 0.
    private func addTyped() {
        let name = typedName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        // Resign first so the number pad is gone before the toast appears; otherwise
        // a UI test can match the keyboard's off-screen "Undo" instead of the toast's.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if number(typedKcal) != nil || number(typedProtein) != nil {
            let item = ItemDraft(name: name, kcal: number(typedKcal) ?? 0, protein: number(typedProtein) ?? 0, edited: true)
            let d = MealDraft(title: name, source: "typed", transcript: name, items: [item])
            FoodLog.shared.save(d, context: context, settings: settings, toasts: toasts)
            dismiss()
            return
        }
        // Already tried the estimator (nothing matched): allow a no-estimate
        // save rather than looping back into Estimating….
        if case .type(.noMatch) = stage {
            let item = ItemDraft(name: name, kcal: 0, protein: 0, edited: false, matched: false)
            let d = MealDraft(title: name, source: "typed", transcript: name, items: [item])
            FoodLog.shared.save(d, context: context, settings: settings, toasts: toasts)
            dismiss()
            return
        }
        estimatingTyped = true
        Task {
            let est: MealEstimator
            if let loaded = estimator { est = loaded } else { est = await FoodLog.shared.estimator() }
            estimator = est
            let result = await MealUnderstanding.estimate(name, with: est)
            show(result, transcript: name, source: "typed")
        }
    }

    #if DEBUG
    /// Fixtures only: stage a state with real USDA numbers and no mic.
    func debugStage(_ s: Stage, capture text: String = "", estimate: MealEstimate? = nil, estimator: MealEstimator? = nil, chip: String? = nil) {
        if let estimator { self.estimator = estimator }
        if let estimate { self.estimate = estimate; draft = MealDraft(estimate: estimate, transcript: text) }
        // Phase first, so its onChange never overrides the staged state.
        switch s {
        case .preparing(let p): capture.debugSet(.preparing(p))
        case .listening: capture.debugSet(.listening, transcript: text)
        default: capture.debugSet(.finished, transcript: text)
        }
        chosenChip = chip
        if case .type(.noMatch) = s {
            typedName = text.isEmpty ? "" : text.prefix(1).uppercased() + text.dropFirst()
        }
        stage = s
        preferLargeDetent()
    }
    func debugEditFirst(where match: (ItemDraft) -> Bool) {
        if let item = draft?.items.first(where: match) { beginEdit(item) }
    }
    #endif
}
