import Charts
import SwiftUI
import WidgetKit

struct StatsEntry: TimelineEntry {
    let date: Date
    let sessions: [PracticeEntry]
}

struct StatsProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatsEntry { StatsEntry(date: .now, sessions: []) }

    func getSnapshot(in context: Context, completion: @escaping (StatsEntry) -> Void) {
        completion(StatsEntry(date: .now, sessions: StatsSnapshot.read()))
    }

    /// The app reloads timelines after each session; the midnight refresh rolls "today" over.
    func getTimeline(in context: Context, completion: @escaping (Timeline<StatsEntry>) -> Void) {
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
        completion(Timeline(entries: [StatsEntry(date: .now, sessions: StatsSnapshot.read())], policy: .after(midnight)))
    }
}

struct StatsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatsEntry

    private struct Bar: Identifiable {
        let day: Date
        let minutes: Double
        let kind: SessionKind
        var id: String { "\(day.timeIntervalSince1970)-\(kind.rawValue)" }
    }

    var body: some View {
        let today = Calendar.current.dateInterval(of: .day, for: entry.date)!
        let practice = entry.sessions.filter { $0.kind == .practice }
        let recording = entry.sessions.filter { $0.kind == .recording }
        let streak = PracticeStats.streak(practice.map(\.start), now: entry.date)

        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Rhythmia", systemImage: "metronome")
                    .font(.caption.bold())
                    .foregroundStyle(Palette.layer(0))
                Spacer(minLength: 0)
                stat("Practice today", PracticeStats.total(practice, in: today), Palette.layer(0))
                stat("Recording today", PracticeStats.total(recording, in: today), Palette.layer(1))
                Label(streak == 1 ? "1-day streak" : "\(streak)-day streak", systemImage: "flame.fill")
                    .font(.caption2.bold())
                    .foregroundStyle(Palette.warning)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if family != .systemSmall {
                let bars = SessionKind.allCases.flatMap { kind in
                    PracticeStats.daily(entry.sessions.filter { $0.kind == kind }, days: 7, now: entry.date)
                        .map { Bar(day: $0.day, minutes: $0.seconds / 60, kind: kind) }
                }
                Chart(bars) { bar in
                    BarMark(x: .value("Day", bar.day, unit: .day), y: .value("Minutes", bar.minutes))
                        .foregroundStyle(by: .value("Kind", bar.kind.title))
                        .cornerRadius(2)
                }
                .chartForegroundStyleScale(["Practice": Palette.layer(0), "Recording": Palette.layer(1)])
                .chartLegend(.hidden)
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .chartYAxis(.hidden)
            }
        }
    }

    private func stat(_ title: String, _ seconds: TimeInterval, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(PracticeStats.format(seconds)).font(.headline).monospacedDigit().foregroundStyle(color)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

@main
struct RhythmiaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PracticeStats", provider: StatsProvider()) { entry in
            StatsWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Practice")
        .description("Today's practice and recording time, your streak and the last 7 days.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
