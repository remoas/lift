import SwiftUI
import SwiftData
import FoodCore

/// The Food tab, the middle of Log / Food / History (AC 124, Ben 12:38pm AST,
/// 28 Nov 2026). Today's protein in a raised card, then the one way in: an
/// in-content 56 pt "Say what you ate" button on iOS 26+, or a full-width
/// Type a meal button everywhere else (AC 125, redesign v2 F1-F4).
struct FoodView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toasts
    @Query private var meals: [MealEntry]
    @State private var sheet: FoodSheetMode?
    @State private var showSettings = false
    private let food = FoodLog.shared

    init() {
        let start = Calendar.current.startOfDay(for: Date())
        _meals = Query(filter: #Predicate<MealEntry> { $0.loggedAt >= start }, sort: \MealEntry.loggedAt)
    }

    var body: some View {
        let today = food.today(meals)
        let total = food.protein(meals, goal: settings.proteinGoal)
        let kcal = today.reduce(0) { $0 + $1.kcal }
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Section {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s4) {
                        Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                        ProteinBlock(total: total, kcal: kcal, meals: today.count)
                            .padding(Theme.Spacing.s4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .cardSurface()
                        if !food.voiceAvailable {
                            // iOS 17–25, or no SpeechTranscriber: the only entry (F3).
                            Button { sheet = .type } label: {
                                Label("Type a meal", systemImage: "plus")
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        } else {
                            if today.isEmpty { VoiceHint() }
                            // F1/F4: in content, under the card (or the lede), so it never
                            // shares a slot with the rest accessory.
                            MicButton { sheet = .voice }
                        }
                    }
                    .padding(.bottom, Theme.Spacing.s1)
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Theme.Colors.bgCanvas)

                if !today.isEmpty {
                    Section {
                        ForEach(Array(today.enumerated()), id: \.element.id) { i, meal in
                            Button { sheet = .meal(meal) } label: { MealRow(meal: meal) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Edit meal")
                                .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.s4 + Theme.Spacing.s4, bottom: 0, trailing: Theme.Spacing.s4 + Theme.Spacing.s4))
                                .listRowSeparator(i == 0 ? .hidden : .visible, edges: .top)
                                .listRowSeparator(i == today.count - 1 ? .hidden : .visible, edges: .bottom)
                                .listRowSeparatorTint(Theme.Colors.separator)
                                .listRowBackground(CardSegment(position: today.count == 1 ? .single : i == 0 ? .top : i == today.count - 1 ? .bottom : .middle, gapBelow: Theme.Spacing.s1))
                                .id(meal.id)
                                .swipeActions(edge: .trailing) {
                                    Button("Delete", role: .destructive) { food.delete(meal, context: context, toasts: toasts) }
                                }
                        }
                        if food.voiceAvailable { typeLink.id("type-link") }
                    } header: {
                        Text("Meals today")
                            .font(Theme.Fonts.label).foregroundStyle(Theme.Colors.textPrimary).textCase(nil)
                    }
                } else if food.voiceAvailable {
                    Section { typeLink.id("type-link") }
                }
                // Room for the toast over the tab bar / rest accessory (QA S2); the mic
                // is in content now, so there is no pill to clear.
                Section {
                    Color.clear
                        .frame(height: listBottomClearance)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .accessibilityHidden(true)
                        .id("food-clearance")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.bgCanvas)
            .onAppear { scrollMealList(proxy) }
            .onChange(of: today.count) { _, _ in scrollMealList(proxy) }
            .onChange(of: toasts.current != nil) { _, _ in scrollMealList(proxy) }
            }
            .navigationTitle("Food")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape").frame(width: Theme.Size.hit, height: Theme.Size.hit)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
        .sheet(item: $sheet) { mode in FoodLogSheet(mode: mode) }
        #if DEBUG
        .onAppear(perform: applyFixture)
        #endif
    }

    /// Only a toast needs room now: its height plus the gap it sits above the bar.
    private var listBottomClearance: CGFloat {
        toasts.current != nil ? 52 + Theme.Spacing.s3 + 48 : 0
    }

    private func scrollMealList(_ proxy: ScrollViewProxy) {
        // Scroll the reserved footer, not the type link: anchoring the link to
        // .bottom parked it under the pill (QA S2).
        let go = { proxy.scrollTo("food-clearance", anchor: .bottom) }
        DispatchQueue.main.async(execute: go)
        // Re-run after the footer grows for the toast, so the new meal stays above it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: go)
    }

    /// Small text link under the meals, away from the mic (AC 125).
    private var typeLink: some View {
        Button { sheet = .type } label: { Label("Type a meal", systemImage: "plus") }
            .buttonStyle(TextActionStyle(secondary: true))
            .listRowSeparator(.hidden)
            .listRowBackground(Theme.Colors.bgCanvas)
    }

    #if DEBUG
    private func applyFixture() {
        guard FoodFixtures.frame != nil else { return }
        if FoodFixtures.frame == "fl-15-meal" {
            if let first = food.today(meals).first { sheet = .meal(first) }
        } else if let mode = FoodFixtures.sheet {
            sheet = mode
        }
    }
    #endif
}

/// "Protein today", "about 96 g" (or "about 96 of 160 g" with a 6 pt line),
/// then calories or the goal remainder. Never Ember (AC 124, 134).
struct ProteinBlock: View {
    let total: DailyProtein
    let kcal: Double
    let meals: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
            Text("Protein today").sectionLabel()
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s2) {
                if meals > 0 && !(total.rounded == 0 && EstimateText.kcal(kcal) == 0) {
                    Text("about").font(.title3).foregroundStyle(Theme.Colors.textSecondary)
                }
                if meals > 0 && total.rounded == 0 && EstimateText.kcal(kcal) == 0 {
                    Text("no estimate")
                        .font(Theme.Fonts.title)
                        .foregroundStyle(Theme.Colors.textPrimary)
                } else {
                    Text("\(meals > 0 ? total.rounded : 0)")
                        .font(Theme.Fonts.numeralHero(52))
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .contentTransition(.numericText())
                    Text(total.goal.map { "of \($0) g" } ?? "g")
                        .font(.title3.monospacedDigit()).foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            if let progress = total.progress {
                ProgressLine(fraction: meals > 0 ? progress : 0)
            }
            Text(total.caption(kcal: kcal, meals: meals))
                .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .animation(Theme.Motion.crossfade, value: total.rounded)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Protein today, \(total.value(meals: meals, kcal: kcal).replacingOccurrences(of: " g", with: " grams")). \(total.caption(kcal: kcal, meals: meals))")
    }
}

/// Empty day with voice (F4): what to say, and where it goes.
private struct VoiceHint: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s2) {
            Text("Say it like you’d tell a friend.")
                .font(.headline).foregroundStyle(Theme.Colors.textPrimary)
            Text("“Two eggs, toast and a protein shake.” Lift gives you about how much protein and how many calories, and asks at most two quick questions.")
                .font(.body).foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Label("Stays on your iPhone.", systemImage: "lock")
                .font(.footnote).foregroundStyle(Theme.Colors.textSecondary)
        }
    }
}

/// "Eggs and yogurt" / "8:10 AM · about 420 kcal" · "about 28 g".
private struct MealRow: View {
    let meal: MealEntry

    var body: some View {
        let estimated = meal.kcal > 0 || meal.protein > 0
        HStack(spacing: Theme.Spacing.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.title).font(.body.weight(.semibold)).foregroundStyle(Theme.Colors.textPrimary).lineLimit(2)
                Text(detail(estimated))
                    .font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
            }
            Spacer(minLength: Theme.Spacing.s2)
            if estimated {
                (Text("about ").foregroundStyle(Theme.Colors.textSecondary)
                 + Text("\(EstimateText.protein(meal.protein))").font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.Colors.textPrimary)
                 + Text(" g").foregroundStyle(Theme.Colors.textSecondary))
                    .font(.subheadline.monospacedDigit())
            }
        }
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }

    private func detail(_ estimated: Bool) -> String {
        let time = meal.loggedAt.formatted(date: .omitted, time: .shortened)
        return estimated ? "\(time) · about \(EstimateText.kcal(meal.kcal)) kcal" : "\(time) · no estimate"
    }
}

/// The Food tab's one primary on iOS 26+ (AC 125, redesign v2 F1/F4): an in-content,
/// full-width 56 pt Ember button, "Say what you ate", with a mic glyph. Not a floating pill.
struct MicButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label("Say what you ate", systemImage: "mic.fill")
                .labelStyle(MicLabelStyle())
                .font(.headline)
                .foregroundStyle(Theme.Colors.onAccent)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.primaryButton)
                .cardSurface(Theme.Radius.button, fill: Theme.Colors.accent, float: true)
                .contentShape(RoundedRectangle.smooth(Theme.Radius.button))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Log a meal by voice")
        .accessibilityInputLabels([Text("Say what you ate"), Text("Log a meal by voice")])
    }
}

private struct MicLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Theme.Spacing.s3) { configuration.icon; configuration.title }
    }
}

/// Quiet determinate line (6 pt protein, 3 pt download) in textPrimary on bgSunken (never Ember).
struct ProgressLine: View {
    let fraction: Double
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Colors.bgSunken)
                Capsule().fill(Theme.Colors.textPrimary)
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Full-width 56 pt bgRaised / textPrimary button with card elevation (Type a meal without the mic, F3).
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.primaryButton)
            .foregroundStyle(Theme.Colors.textPrimary)
            .cardSurface(Theme.Radius.button)
            .contentShape(RoundedRectangle.smooth(Theme.Radius.button))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
