import Foundation
import SwiftData
import WidgetKit

/// Synced through iCloud (CloudKit), so every property needs a default.
@Model
final class PracticeSession {
    var start: Date = Date.distantPast
    var duration: TimeInterval = 0
    var bpm: Int = 0
    /// "4" for one rhythm, "3:2" for a polyrhythm, "" for a timed session.
    var rhythms: String = ""
    var kind: String = SessionKind.practice.rawValue

    init(start: Date, duration: TimeInterval, bpm: Int, rhythms: String, kind: SessionKind) {
        self.start = start
        self.duration = duration
        self.bpm = bpm
        self.rhythms = rhythms
        self.kind = kind.rawValue
    }

    var entry: PracticeEntry {
        PracticeEntry(start: start, duration: duration, kind: SessionKind(rawValue: kind) ?? .practice)
    }

    static let minimumDuration: TimeInterval = 10

    static func log(_ run: MetronomeEngine.Run, in context: ModelContext) {
        log(start: run.start, end: run.end, kind: .practice, bpm: run.bpm, rhythms: run.rhythms, in: context)
    }

    /// Records a session; anything shorter than `minimumDuration` is dropped.
    static func log(start: Date, end: Date, kind: SessionKind, bpm: Int = 0, rhythms: String = "", in context: ModelContext) {
        let duration = end.timeIntervalSince(start)
        guard duration >= minimumDuration else { return }
        context.insert(PracticeSession(start: start, duration: duration, bpm: bpm, rhythms: rhythms, kind: kind))
        try? context.save()
        syncWidget(context)
    }

    static func syncWidget(_ context: ModelContext) {
        guard StatsSnapshot.url != nil else { return }
        let sessions = (try? context.fetch(FetchDescriptor<PracticeSession>())) ?? []
        StatsSnapshot.write(sessions.map(\.entry))
        WidgetCenter.shared.reloadAllTimelines()
    }
}
