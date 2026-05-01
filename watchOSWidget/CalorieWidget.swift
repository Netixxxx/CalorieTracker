import WidgetKit
import SwiftUI

private extension Color {
    static let watchAccent = Color(red: 0.114, green: 0.620, blue: 0.459)
}

// MARK: - Timeline Entry

struct CalorieEntry: TimelineEntry {
    let date: Date
    let summary: WatchSummary
}

// MARK: - Timeline Provider

struct CalorieProvider: TimelineProvider {

    func placeholder(in context: Context) -> CalorieEntry {
        CalorieEntry(date: Date(), summary: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (CalorieEntry) -> Void) {
        let summary = WatchSharedStore.shared.loadSummary()
        completion(CalorieEntry(date: Date(), summary: summary))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CalorieEntry>) -> Void) {
        let summary = WatchSharedStore.shared.loadSummary()
        let entry = CalorieEntry(date: Date(), summary: summary)
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))
        completion(timeline)
    }
}

// MARK: - Widget View

struct CalorieWidgetView: View {

    let entry: CalorieEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            circularView
        case .accessoryRectangular:
            rectangularView
        case .accessoryInline:
            inlineView
        case .accessoryCorner:
            cornerView
        default:
            circularView
        }
    }

    // MARK: Circular

    private var circularView: some View {
        Gauge(value: entry.summary.progress) {
            EmptyView()
        } currentValueLabel: {
            Text("\(Int(entry.summary.remaining))")
                .font(.system(size: 11, weight: .bold))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(Color.watchAccent)
    }

    // MARK: Rectangular

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Калории")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Text("\(Int(entry.summary.remaining)) ккал")
                .font(.system(size: 16, weight: .bold))
            Gauge(value: entry.summary.progress) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .tint(Color.watchAccent)
        }
    }

    // MARK: Inline

    private var inlineView: some View {
        Text("🍎 \(Int(entry.summary.remaining)) ккал")
    }

    // MARK: Corner

    private var cornerView: some View {
        Gauge(value: entry.summary.progress) {
            EmptyView()
        } currentValueLabel: {
            Text("\(Int(entry.summary.remaining))")
                .font(.system(size: 11, weight: .bold))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(Color.watchAccent)
        .widgetLabel {
            Text("\(Int(entry.summary.remaining)) ккал")
        }
    }
}

// MARK: - Widget

struct CalorieWidget: Widget {
    let kind = "CalorieWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CalorieProvider()) { entry in
            CalorieWidgetView(entry: entry)
        }
        .configurationDisplayName("Калории")
        .description("Показывает остаток калорий на сегодня.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
            .accessoryCorner
        ])
    }
}
