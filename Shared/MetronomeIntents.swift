import AppIntents

/// Lets widgets, the Live Activity, Siri and Shortcuts start and stop the metronome.
/// The system runs these intents in the app's process, where the app has set the handlers.
enum MetronomeControl {
    static var toggle: (() -> Void)?
    static var stop: (() -> Void)?
}

struct ToggleMetronomeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Start or Stop the Metronome"
    static let description = IntentDescription("Plays the metronome with your last settings, or stops it.")

    @MainActor func perform() async throws -> some IntentResult {
        MetronomeControl.toggle?()
        return .result()
    }
}

#if os(iOS)
struct StopMetronomeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop the Metronome"

    @MainActor func perform() async throws -> some IntentResult {
        MetronomeControl.stop?()
        return .result()
    }
}
#endif
