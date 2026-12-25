#if os(iOS)
import ActivityKit
import Foundation

/// Live Activity while the metronome plays: tempo and rhythm on the Lock Screen and in the Dynamic Island.
struct MetronomeActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var bpm: Int
        var rhythm: String
    }

    var started: Date
}
#endif
