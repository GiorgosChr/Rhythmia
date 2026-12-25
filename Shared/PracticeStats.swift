import Foundation

enum SessionKind: String, Codable, CaseIterable, Identifiable {
    case practice, recording
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var symbol: String { self == .practice ? "music.note" : "record.circle" }
}

struct PracticeEntry: Codable, Equatable {
    var start: Date
    var duration: TimeInterval
    var kind: SessionKind
}

struct DayTotal: Identifiable, Equatable {
    let day: Date
    let seconds: TimeInterval
    var id: Date { day }
}

enum PracticeStats {
    /// Seconds on each of the `days` days ending today, oldest first.
    static func daily(_ entries: [PracticeEntry], days: Int, now: Date = .now, calendar: Calendar = .current) -> [DayTotal] {
        var totals: [Date: TimeInterval] = [:]
        for e in entries { totals[calendar.startOfDay(for: e.start), default: 0] += e.duration }
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().map { back in
            let day = calendar.date(byAdding: .day, value: -back, to: today)!
            return DayTotal(day: day, seconds: totals[day] ?? 0)
        }
    }

    static func total(_ entries: [PracticeEntry], in interval: DateInterval) -> TimeInterval {
        entries.filter { interval.contains($0.start) }.reduce(0) { $0 + $1.duration }
    }

    /// Consecutive days with a session, ending today (or yesterday if today has none yet).
    static func streak(_ starts: [Date], now: Date = .now, calendar: Calendar = .current) -> Int {
        let days = Set(starts.map { calendar.startOfDay(for: $0) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var count = 0
        while days.contains(day) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    static func format(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

/// The session log as JSON in the shared app-group container, for the widget.
/// Only active when the app is signed with a team (the group ID needs the team prefix).
enum StatsSnapshot {
    static var url: URL? {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "RhythmiaTeamPrefix") as? String, !prefix.isEmpty,
              let group = Bundle.main.object(forInfoDictionaryKey: "RhythmiaAppGroup") as? String
        else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("stats.json")
    }

    /// Small settings the widget shows (the daily goal), in the shared app-group defaults.
    static var defaults: UserDefaults? {
        guard url != nil, let group = Bundle.main.object(forInfoDictionaryKey: "RhythmiaAppGroup") as? String else { return nil }
        return UserDefaults(suiteName: group)
    }

    static func write(_ entries: [PracticeEntry]) {
        guard let url, let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func read() -> [PracticeEntry] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([PracticeEntry].self, from: data)) ?? []
    }
}
