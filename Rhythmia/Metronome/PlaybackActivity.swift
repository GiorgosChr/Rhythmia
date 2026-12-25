#if os(iOS)
import ActivityKit

/// Starts, updates and ends the metronome's Live Activity.
enum PlaybackActivity {
    private static var activity: Activity<MetronomeActivityAttributes>?

    static func start(bpm: Int, rhythm: String) {
        guard activity == nil else { return update(bpm: bpm, rhythm: rhythm) }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = MetronomeActivityAttributes.ContentState(bpm: bpm, rhythm: rhythm)
        activity = try? Activity.request(attributes: .init(started: .now), content: .init(state: state, staleDate: nil))
    }

    static func update(bpm: Int, rhythm: String) {
        guard let activity else { return }
        let state = MetronomeActivityAttributes.ContentState(bpm: bpm, rhythm: rhythm)
        guard state != activity.content.state else { return }
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    static func end() {
        guard let ending = activity else { return }
        activity = nil
        Task { await ending.end(nil, dismissalPolicy: .immediate) }
    }
}
#endif
