import SwiftUI
import WidgetKit
import LiftCore

/// This week's trained days. Tap opens Log through lift://workout.
struct TrainingEntry: TimelineEntry {
    var date: Date
    var snapshot: TrainingWeekSnapshot
}

struct TrainingProvider: TimelineProvider {
    func placeholder(in context: Context) -> TrainingEntry {
        TrainingEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (TrainingEntry) -> Void) {
        completion(TrainingEntry(date: Date(), snapshot: TrainingSnapshotStore.load() ?? .placeholder))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TrainingEntry>) -> Void) {
        let now = Date()
        let entry = TrainingEntry(date: now, snapshot: TrainingSnapshotStore.load() ?? .placeholder)
        let refresh = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(6 * 3600)
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }
}

struct TrainingWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TrainingSnapshotStore.widgetKind, provider: TrainingProvider()) { entry in
            TrainingWeekWidgetView(entry: entry)
        }
        .configurationDisplayName("This week")
        .description("Days you've trained this week.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct TrainingWeekWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: TrainingEntry

    private let ember = Color(red: 1, green: 0x8A / 255, blue: 0x3D / 255)
    private let ink = Color(red: 0xF5 / 255, green: 0xF4 / 255, blue: 0xF1 / 255)
    private let secondary = Color(red: 0xA6 / 255, green: 0xA3 / 255, blue: 0x9E / 255)
    private let canvas = Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0C / 255)

    private var accessory: Bool { family == .accessoryRectangular }

    /// A snapshot saved last week still has lastTrained. Dots follow the week
    /// that is open now, so Monday starts empty without opening Lift.
    private var snapshot: TrainingWeekSnapshot {
        var snap = entry.snapshot
        let start = Week.start(of: entry.date)
        if !Calendar.current.isDate(snap.weekStart, inSameDayAs: start) {
            snap.weekStart = start
            snap.trained = Array(repeating: false, count: 7)
        }
        if snap.trained.count != 7 { snap.trained = Array(repeating: false, count: 7) }
        return snap
    }

    var body: some View {
        content
            .widgetURL(RestLinks.workout)
            .containerBackground(for: .widget) {
                if accessory { AccessoryWidgetBackground() } else { canvas }
            }
    }

    @ViewBuilder private var content: some View {
        if accessory {
            VStack(alignment: .leading, spacing: 4) {
                dots(side: 8, showLetters: false)
                Text(snapshot.status(now: entry.date))
                    .font(.caption2.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("This week")
                    .font(.headline)
                    .foregroundStyle(ink)
                dots(side: family == .systemMedium ? 16 : 12, showLetters: family == .systemMedium)
                Text(snapshot.status(now: entry.date))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func dots(side: CGFloat, showLetters: Bool) -> some View {
        let cal = Calendar.current
        let snap = snapshot
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                let on = snap.trained[index]
                let day = cal.date(byAdding: .day, value: index, to: snap.weekStart) ?? snap.weekStart
                let isToday = cal.isDate(day, inSameDayAs: entry.date)
                VStack(spacing: 4) {
                    if showLetters {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(secondary)
                    }
                    Circle()
                        .fill(on ? (accessory ? Color.primary : ember) : Color.clear)
                        .overlay {
                            Circle().strokeBorder(stroke(on: on, today: isToday), lineWidth: on ? 0 : 1.5)
                        }
                        .frame(width: side, height: side)
                        .widgetAccentable(on)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snap.accessibilitySummary())
    }

    private func stroke(on: Bool, today: Bool) -> Color {
        if on { return accessory ? .primary : ember }
        if today { return accessory ? .primary : ink }
        return accessory ? Color.secondary : secondary.opacity(0.8)
    }
}
