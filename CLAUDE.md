# Rhythmia

A native metronome, tuner and practice tracker for iOS and macOS, built as one SwiftUI multiplatform target.

## Features
- **Metronome** with **1 rhythm** or **2 rhythms (polyrhythm, e.g. 3:2)**. Each rhythm has its own beat count (1–12) and sound; BPM (which counts rhythm 1's beats) and play/stop are shared. The visual draws beats as dots on one circle, joined into a regular polygon per rhythm with beat 1 at 12 o'clock. A hand sweeps once per bar, and each dot glows and pulses exactly when its click sounds.
- **Rhythm builder**: up to 4 layers, or **Randomize** for a random 2-layer polyrhythm (two different beat counts 2–9, beat 1 always on); **Export MIDI** saves 4 bars as a format-0 MIDI file on GM drum channel 10 (`MIDIExport`), each on its own concentric ring with 1–16 steps; choose which beats play by clicking the numbered beat buttons under each layer, or the dots on the rings (e.g. only 1, 3 and 4 of a 5-beat layer). Each layer's lines join only the beats that play. The outer layer sets the bar and BPM counts its steps. The pattern is saved between launches.
- **Tuner**: chromatic, or a guitar tuning (6- and 7-string standard, drop and open presets, plus custom tunings the user creates and edits). In tuning mode it picks the nearest string automatically, or the user taps a string to lock it. A shaded in-tune band (±2/5/10 ¢) sits on the cents gauge. An input menu picks the microphone or audio interface (Core Audio device on macOS, `AVAudioSession` input on iOS; saved, falls back to the system default). A4 is adjustable (default 440 Hz); mic permission and denied states are handled.
- **Stats** for two session kinds, **Practice** and **Recording**. Practice is logged automatically whenever the metronome runs (unless the manual timer is running); a start/stop timer logs either kind. The screen shows today and this week's totals, a streak, and a 14-day chart for the selected kind.
- **macOS widget** (small and medium): today's practice and recording time, the streak, and a 7-day chart. It reads a JSON copy of the session log from the app-group container, which only works when the app is signed with a team.
- Light and dark themes follow the system, with a manual override in Settings.
- Look: **violet is the main color**: the `AccentColor` asset, `Palette.accent`, layer 1 and Practice. Further layers are cyan, pink and lime. Dots are neon: they always glow and flare white-hot when they sound. Polygon lines are thin and dimmed, and the gray hand is thin and stops short of the dots. On macOS the window opens at 1040×760 (minimum 860×640). iOS uses the macOS window background (#ECECEC light, #1E1E1E dark), not black.

## App icon
A violet neon wireframe: a tesseract whose inner cell is a square pyramid (an outer cube, with its bottom corners wired to the pyramid's base and its top corners to the apex), on the app's background color. iOS and macOS both use `#1E1E1E` (the iOS light and dark slots hold the same image; macOS adds the rounded tile). The images are in `Rhythmia/Assets.xcassets/AppIcon.appiconset`. Regenerate them with `tools/make-icon.swift` (`swift tools/make-icon.swift <out.png> <ios|mac> <background hex>`), then resize the Mac sizes with `sips`.

## Micro-interactions (use them across the app)
- **Toggle squash**: toggle knobs squash and stretch with a spring as they travel (`SquashToggleStyle`).
- **Tap pill glide**: in segmented controls and tab bars, the selection pill slides between options via `matchedGeometryEffect` (`PillPicker`; the iOS tab bar is a `PillPicker` over a `TabView` with its system bar hidden).
- **Skeleton handoff**: loading views show shimmer skeletons that crossfade into the real content (`.skeleton(loading)`), used for stats on load and for the tuner while the mic starts.

## Stack
- SwiftUI, iOS 17+ / macOS 14+, Swift 5 language mode, **no third-party dependencies**.
- Audio: `AVAudioEngine` + one `AVAudioSourceNode` that counts samples and mixes pre-synthesized clicks, giving sample-accurate timing (no timers).
- Visual sync: `TimelineView(.animation)` reads the bar phase from the render clock (`MetronomeEngine.barPhase(at:)`), minus output latency and the user's visual offset.
- Tuner: input-node tap + YIN pitch detection (Accelerate / vDSP) over a 4096-sample window.
- Persistence: SwiftData (`PracticeSession`). Charts: Swift Charts.

## Layout
- `Rhythmia/RhythmiaApp.swift`: app, navigation (TabView on iOS, sidebar on macOS), Settings
- `Rhythmia/Metronome/`: `MetronomeEngine` (+ `Layer`, and `ClickRenderer`, the real-time part), `MetronomeView` (+ shared `RhythmCircle`, `BPMControl`, `LayerRow`, `PlayButton`, `AdaptiveStack`)
- `Rhythmia/Builder/`: `BuilderView` (the rhythm builder), `MIDIExport` (+ `MIDIDocument`)
- `Rhythmia/Tuner/`: `PitchDetector` (YIN + `Note`), `Tunings` (presets), `TunerEngine`, `TunerView` (+ `TuningEditor`, `CentsGauge`)
- `Rhythmia/Stats/`: `PracticeSession` model (+ widget sync), `StatsView`
- `Rhythmia/UI/Components.swift`: theme, `SquashToggleStyle`, `PillPicker`, skeleton/shimmer
- `Shared/` (app + widget): `Palette`, `PracticeStats` (+ `SessionKind`, `PracticeEntry`, `StatsSnapshot`)
- `RhythmiaWidget/`: WidgetKit extension, macOS only (embedded with a `macos` platform filter)
- `RhythmiaTests/`: Swift Testing (YIN accuracy, note/tuning math, sample-exact polyrhythm and masked clicks, stats)

The Xcode project uses synchronized folders, so adding a file to `Rhythmia/`, `Shared/`, `RhythmiaWidget/` or `RhythmiaTests/` needs no project edit. `Shared/` belongs to both the app and widget targets.

## README screenshots
Debug builds take `-screenshots`: sample stats in memory (the real log is untouched; `Rhythmia/UI/ScreenshotMode.swift`). On macOS, `-screenshots <folder> -ApplePersistenceIgnoreState YES` also captures each tab and quits (without the second flag a restored session with no window captures nothing); keep the app frontmost while it runs (e.g. `osascript -e 'tell application id "com.giorgoschr.Rhythmia" to activate'` in a loop), or the shots come out with an inactive gray window; the app is sandboxed, so use a folder inside `~/Library/Containers/com.giorgoschr.Rhythmia/Data/`. On iOS, launch with `xcrun simctl launch <sim> com.giorgoschr.Rhythmia -screenshots`, pick the tab with `simctl spawn <sim> defaults write com.giorgoschr.Rhythmia section <tab>` and capture with `simctl io <sim> screenshot`. The shots live in `docs/screenshots/` (dark mode, Mac at 1040×760).

## Rules
- The engine plays one `Source` at a time (`.metronome` or `.builder`), with up to 4 layers. Each layer's `active` bitmask says which steps sound.
- `ClickRenderer.render` runs on the audio thread: no allocation, no blocking locks, no Swift arrays of classes. The main thread only talks to it through `update`, `snapshot` and `reset` (`reset` only while the engine is stopped).
- Build audio callbacks (render blocks, taps) in nonisolated or static code, never in main-actor code.
- The tuner stops the metronome when it starts, because the mic would hear the clicks.
- iOS audio session: `.playback` for the metronome, `.playAndRecord` + `.measurement` while the tuner runs. macOS has no `AVAudioSession`.

## Build & run (needs Xcode 16+)
```sh
# macOS
xcodebuild -project Rhythmia.xcodeproj -scheme Rhythmia -destination 'platform=macOS' build
open "$(xcodebuild -project Rhythmia.xcodeproj -scheme Rhythmia -showBuildSettings -destination 'platform=macOS' | awk '/ BUILT_PRODUCTS_DIR /{print $3}')/Rhythmia.app"

# iOS Simulator
xcodebuild -project Rhythmia.xcodeproj -scheme Rhythmia -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build

# Tests
xcodebuild -project Rhythmia.xcodeproj -scheme Rhythmia -destination 'platform=macOS' test
```
For a device, set your team under Signing & Capabilities. macOS builds sign locally ("-") by default. The widget needs a team: the app group is `$(TeamIdentifierPrefix)com.giorgoschr.Rhythmia`, and without a team prefix `StatsSnapshot` turns itself off.
