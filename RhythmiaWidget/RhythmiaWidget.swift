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
        let practiced = PracticeStats.total(practice, in: today)

        switch family {
        #if os(iOS)
        case .accessoryCircular:  // goal ring on the Lock Screen
            let goal = Double(StatsSnapshot.defaults?.integer(forKey: "dailyGoal").nonZero ?? 30) * 60
            Gauge(value: min(1, practiced / goal)) {
                Image(systemName: "metronome")
            } currentValueLabel: {
                Text("\(Int(practiced / 60))")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Rhythmia", systemImage: "metronome").font(.caption.bold())
                Text("\(PracticeStats.format(practiced)) today").font(.headline)
                Label("\(streak)-day streak", systemImage: "flame.fill").font(.caption)
            }
        case .accessoryInline:
            Label("\(PracticeStats.format(practiced)) · \(streak)-day streak", systemImage: "metronome")
        #endif
        default:
            card(practiced: practiced, recording: PracticeStats.total(recording, in: today), streak: streak)
        }
    }

    @ViewBuilder private func card(practiced: TimeInterval, recording recorded: TimeInterval, streak: Int) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Rhythmia", systemImage: "metronome")
                    .font(.caption.bold())
                    .foregroundStyle(Palette.layer(0))
                Spacer(minLength: 0)
                stat("Practice today", practiced, Palette.layer(0))
                stat("Recording today", recorded, Palette.layer(1))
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
struct RhythmiaWidgets: WidgetBundle {
    var body: some Widget {
        StatsWidget()
        QuickStartWidget()
        #if os(iOS)
        MetronomeLiveActivity()
        #endif
    }
}

struct StatsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PracticeStats", provider: StatsProvider()) { entry in
            StatsWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Practice")
        .description("Today's practice and recording time, your streak and the last 7 days.")
        .supportedFamilies(Self.families)
    }

    #if os(iOS)
    static let families: [WidgetFamily] = [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline]
    #else
    static let families: [WidgetFamily] = [.systemSmall, .systemMedium]
    #endif
}

/// One tap starts the metronome with your last settings (it plays in the background).
struct QuickStartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickStart", provider: StatsProvider()) { _ in
            QuickStartView().containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Metronome")
        .description("Start or stop the metronome without opening the app.")
        .supportedFamilies(Self.families)
    }

    #if os(iOS)
    static let families: [WidgetFamily] = [.systemSmall, .accessoryCircular]
    #else
    static let families: [WidgetFamily] = [.systemSmall]
    #endif
}

private struct QuickStartView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Button(intent: ToggleMetronomeIntent()) {
            if family == .systemSmall {
                VStack(spacing: 10) {
                    ZStack {
                        Circle().fill(Palette.accent.gradient).frame(width: 64, height: 64)
                            .shadow(color: Palette.accent.opacity(0.7), radius: 10)
                        Image(systemName: "playpause.fill").font(.title2.bold()).foregroundStyle(.white)
                    }
                    Text("Metronome").font(.caption.bold())
                }
            } else {
                Image(systemName: "playpause.fill").font(.title2)
            }
        }
        .buttonStyle(.plain)
    }
}

#if os(iOS)
import ActivityKit

/// Lock Screen and Dynamic Island while the metronome plays.
struct MetronomeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MetronomeActivityAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "metronome.fill").font(.title).foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(context.state.bpm) BPM").font(.title2.bold()).monospacedDigit()
                    Text("\(context.state.rhythm) · ") + Text(timerInterval: context.attributes.started...Date.distantFuture, countsDown: false)
                }
                Spacer()
                Button(intent: StopMetronomeIntent()) {
                    Image(systemName: "stop.fill").font(.title3.bold()).frame(width: 44, height: 44)
                }
                .tint(Palette.accent)
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.6))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("\(context.state.bpm)", systemImage: "metronome.fill").font(.title3.bold()).foregroundStyle(Palette.accent)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Button(intent: StopMetronomeIntent()) { Image(systemName: "stop.fill") }.tint(Palette.accent)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("\(context.state.rhythm) · ") + Text(timerInterval: context.attributes.started...Date.distantFuture, countsDown: false)
                }
            } compactLeading: {
                Image(systemName: "metronome.fill").foregroundStyle(Palette.accent)
            } compactTrailing: {
                Text("\(context.state.bpm)").monospacedDigit().foregroundStyle(Palette.accent)
            } minimal: {
                Image(systemName: "metronome.fill").foregroundStyle(Palette.accent)
            }
        }
    }
}
#endif

private extension Int {
    var nonZero: Int? { self == 0 ? nil : self }
}
