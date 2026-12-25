import Charts
import SwiftData
import SwiftUI

struct StatsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PracticeSession.start) private var sessions: [PracticeSession]
    @State private var loading = true
    @AppStorage("statsKind") private var kind = SessionKind.practice
    /// Running manual timer: start time (seconds since 1970), 0 when stopped. Survives relaunches.
    @AppStorage("timerStart") private var timerStart = 0.0
    @AppStorage("timerKind") private var timerKind = SessionKind.practice
    @AppStorage("dailyGoal") private var goalMinutes = 30

    var body: some View {
        let entries = sessions.map(\.entry).filter { $0.kind == kind }
        let calendar = Calendar.current
        let now = Date.now
        let streak = PracticeStats.streak(entries.map(\.start), now: now)
        let color = Palette.layer(kind == .practice ? 0 : 1)

        ScrollView {
            VStack(spacing: 20) {
                PillPicker(selection: $kind, options: SessionKind.allCases) { Label($0.title, systemImage: $0.symbol) }
                    .frame(maxWidth: 360)

                timerCard

                VStack(spacing: 20) {
                    if kind == .practice {
                        GoalCard(today: PracticeStats.total(entries, in: calendar.dateInterval(of: .day, for: now)!))
                    }
                    HStack(spacing: 12) {
                        StatTile(title: "Today", value: PracticeStats.format(PracticeStats.total(entries, in: calendar.dateInterval(of: .day, for: now)!)))
                        StatTile(title: "This week", value: PracticeStats.format(PracticeStats.total(entries, in: calendar.dateInterval(of: .weekOfYear, for: now)!)))
                        StatTile(title: "Streak", value: streak == 1 ? "1 day" : "\(streak) days")
                    }

                    Chart {
                        ForEach(PracticeStats.daily(entries, days: 14, now: now)) { day in
                            BarMark(x: .value("Day", day.day, unit: .day), y: .value("Minutes", day.seconds / 60))
                                .foregroundStyle(color.gradient)
                                .cornerRadius(4)
                        }
                        if kind == .practice {
                            RuleMark(y: .value("Goal", goalMinutes))
                                .foregroundStyle(Palette.accent.opacity(0.6))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                .annotation(position: .top, alignment: .leading) {
                                    Text("goal").font(.caption2).foregroundStyle(.secondary)
                                }
                        }
                    }
                    .chartYAxisLabel("min")
                    .frame(height: 220)

                    if entries.isEmpty {
                        Text(kind == .practice
                            ? "Practice is logged automatically while the metronome runs, or time it yourself above."
                            : "Use the timer above to log recording sessions.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .skeleton(loading)
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .task {
            // SwiftData loads almost instantly; a short minimum avoids a one-frame skeleton flash.
            try? await Task.sleep(for: .milliseconds(300))
            loading = false
        }
    }

    private var timerCard: some View {
        let running = timerStart > 0
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(running ? "Timing \(timerKind.title.lowercased())" : "Timer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if running {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(Duration.seconds(context.date.timeIntervalSince1970 - timerStart).formatted(.time(pattern: .hourMinuteSecond)))
                            .font(.title2.bold())
                            .monospacedDigit()
                    }
                } else {
                    Text("Time a \(kind.title.lowercased()) session").font(.headline)
                }
            }
            Spacer()
            Button(running ? "Stop" : "Start", systemImage: running ? "stop.fill" : kind.symbol) {
                running ? stopTimer() : startTimer()
            }
            .buttonStyle(.borderedProminent)
            .tint(running ? .red : Palette.layer(kind == .practice ? 0 : 1))
            .controlSize(.large)
        }
        .padding()
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: running)
    }

    private func startTimer() {
        timerKind = kind
        timerStart = Date.now.timeIntervalSince1970
    }

    private func stopTimer() {
        PracticeSession.log(start: Date(timeIntervalSince1970: timerStart), end: .now, kind: timerKind, in: context)
        timerStart = 0
    }
}

private struct StatTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }
}
