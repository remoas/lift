import SwiftUI
import SwiftData
import FoodCore

/// Protein line and mic on the Log (AC 124, 125). Typographic, no card.
struct FoodTotalSection: View {
    var onMic: () -> Void
    var onType: () -> Void

    @Environment(AppSettings.self) private var settings
    @Query private var meals: [MealEntry]
    private let food = FoodLog.shared

    init(onMic: @escaping () -> Void, onType: @escaping () -> Void) {
        self.onMic = onMic
        self.onType = onType
        let start = Calendar.current.startOfDay(for: Date())
        _meals = Query(filter: #Predicate<MealEntry> { $0.loggedAt >= start }, sort: \MealEntry.loggedAt)
    }

    var body: some View {
        let total = food.protein(meals, goal: settings.proteinGoal)
        Section {
            HStack(alignment: .center, spacing: Theme.Spacing.s4) {
                ProteinLine(total: total)
                Spacer(minLength: 0)
                if food.voiceAvailable {
                    MicButton(action: onMic)
                }
            }
            .frame(minHeight: 56)
            .padding(.top, Theme.Spacing.s3)
            .listRowSeparator(.hidden)
            .listRowBackground(Theme.Colors.bgCanvas)
            if !food.voiceAvailable {
                // iOS 17–25, or no SpeechTranscriber: the only meal entry (01c).
                Button("Type a meal", action: onType)
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.top, Theme.Spacing.s4)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.Colors.bgCanvas)
            }
        }
        .listSectionSpacing(0)
    }
}

/// "Meals today" rows and, with the mic, the small Type a meal link (AC 125).
struct FoodMealsSection: View {
    var onType: () -> Void
    var onOpen: (MealEntry) -> Void

    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toasts
    @Query private var meals: [MealEntry]
    private let food = FoodLog.shared

    init(onType: @escaping () -> Void, onOpen: @escaping (MealEntry) -> Void) {
        self.onType = onType
        self.onOpen = onOpen
        let start = Calendar.current.startOfDay(for: Date())
        _meals = Query(filter: #Predicate<MealEntry> { $0.loggedAt >= start }, sort: \MealEntry.loggedAt)
    }

    var body: some View {
        let today = food.today(meals)
        Section {
            if !today.isEmpty {
                Text("Meals today")
                    .sectionLabel()
                    .padding(.top, Theme.Spacing.s4)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.Colors.bgCanvas)
                ForEach(today) { meal in
                    Button { onOpen(meal) } label: {
                        HStack(spacing: Theme.Spacing.s3) {
                            Text(meal.title).font(.body).foregroundStyle(Theme.Colors.textPrimary).lineLimit(1)
                            Spacer(minLength: Theme.Spacing.s2)
                            Text(rowText(meal)).font(Theme.Fonts.secondary).foregroundStyle(Theme.Colors.textSecondary)
                        }
                        .frame(minHeight: Theme.Size.hit)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit meal")
                    .listRowSeparatorTint(Theme.Colors.separator)
                    .listRowBackground(Theme.Colors.bgCanvas)
                    .swipeActions(edge: .trailing) {
                        Button("Delete", role: .destructive) { food.delete(meal, context: context, toasts: toasts) }
                    }
                }
            }
            if food.voiceAvailable {
                Button("Type a meal", action: onType)
                    .font(.subheadline)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(minHeight: Theme.Size.hit)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.Colors.bgCanvas)
            }
        }
        .listSectionSpacing(0)
    }

    private func rowText(_ meal: MealEntry) -> String {
        meal.sortedItems.allSatisfy({ $0.kcal == 0 && $0.protein == 0 }) ? "no estimate" : EstimateText.rowProtein(meal.protein)
    }
}

/// "96 g protein today", or with a goal "Protein" over "96 of 160 g" and a 3 pt line.
struct ProteinLine: View {
    let total: DailyProtein

    var body: some View {
        if let goal = total.goal, let progress = total.progress {
            VStack(alignment: .leading, spacing: Theme.Spacing.s1) {
                Text("Protein").font(.subheadline).foregroundStyle(Theme.Colors.textSecondary)
                (Text("\(total.rounded)").font(Theme.Fonts.title.monospacedDigit()).foregroundStyle(Theme.Colors.textPrimary)
                 + Text(" of \(goal) g").font(.body.monospacedDigit()).foregroundStyle(Theme.Colors.textSecondary))
                ProgressLine(fraction: progress)
                    .padding(.top, Theme.Spacing.s1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Protein, \(total.rounded) of \(goal) grams today")
        } else {
            (Text("\(total.rounded)").font(Theme.Fonts.title.monospacedDigit()).foregroundStyle(Theme.Colors.textPrimary)
             + Text(" g protein today").font(.body).foregroundStyle(Theme.Colors.textSecondary))
                .accessibilityLabel("\(total.rounded) grams of protein today")
        }
    }
}

/// Quiet 3 pt determinate line in textPrimary on a separator track (never Ember).
struct ProgressLine: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Colors.separator)
                Capsule().fill(Theme.Colors.textPrimary)
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: Theme.Size.restLine)
        .accessibilityHidden(true)
    }
}

/// 56 pt Ember stroke circle with an Ember mic glyph; not a filled primary.
struct MicButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "mic")
                .font(.title3.weight(.medium))
                .foregroundStyle(Theme.Colors.accent)
                .frame(width: 56, height: 56)
                .overlay(Circle().strokeBorder(Theme.Colors.accent, lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Log a meal by voice")
    }
}

/// Full-width 56 pt bgSunken / textPrimary button (Type a meal without the mic).
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.primaryButton)
            .foregroundStyle(Theme.Colors.textPrimary)
            .background(Theme.Colors.bgSunken, in: .continuous(Theme.Radius.button))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
