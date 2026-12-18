<p align="center">
  <img src="Rhythmia/Assets.xcassets/AppIcon.appiconset/icon-ios-1024-dark.png" alt="Rhythmia icon" width="180">
</p>

# Rhythmia

A metronome, polyrhythm builder, tuner and practice tracker for macOS and iOS, built with SwiftUI.

**Version 1.0**, the first version of the app. See [Releases](https://github.com/GiorgosChr/Rhythmia/releases) for the version history.

## Features

- **Metronome** with one rhythm or two (polyrhythms such as 3:2), drawn as neon polygons on a circle.
- **Rhythm builder**: up to 4 layers, where you choose which beats play. Randomize creates a 2-layer polyrhythm, and Export MIDI saves the pattern.
- **Tuner**: chromatic or guitar tunings (6- and 7-string standard, drop, open, and your own), with a choice of input device.
- **Stats**: practice and recording time, a streak and a chart, plus a macOS widget.

## Screenshots

| | macOS | iOS |
|---|---|---|
| **Metronome** | <img src="docs/screenshots/mac-metronome.png" alt="Metronome on macOS" width="520"> | <img src="docs/screenshots/ios-metronome.png" alt="Metronome on iOS" width="180"> |
| **Rhythm builder** | <img src="docs/screenshots/mac-builder.png" alt="Rhythm builder on macOS" width="520"> | <img src="docs/screenshots/ios-builder.png" alt="Rhythm builder on iOS" width="180"> |
| **Tuner** | <img src="docs/screenshots/mac-tuner.png" alt="Tuner on macOS" width="520"> | <img src="docs/screenshots/ios-tuner.png" alt="Tuner on iOS" width="180"> |
| **Stats** | <img src="docs/screenshots/mac-stats.png" alt="Stats on macOS" width="520"> | <img src="docs/screenshots/ios-stats.png" alt="Stats on iOS" width="180"> |

## Install

You need a Mac with **Xcode 16 or later** and this repository:

```sh
git clone git@github.com:GiorgosChr/Rhythmia.git
open Rhythmia/Rhythmia.xcodeproj
```

### macOS

1. In Xcode, choose **My Mac** as the run destination and press **⌘R**.
2. To keep the app, choose **Product → Archive**, then **Distribute App → Copy App**, and move `Rhythmia.app` to `/Applications`.

The widget needs the app signed with a team: select the **Rhythmia** and **RhythmiaWidget** targets, open **Signing & Capabilities**, and choose your team.

### iOS

1. Connect your iPhone and turn on **Developer Mode** (Settings → Privacy & Security).
2. In Xcode, select the **Rhythmia** target, open **Signing & Capabilities**, and choose your team. A free Apple ID works.
3. Choose your iPhone as the run destination and press **⌘R**.
4. The first time, trust the developer on the phone under Settings → General → VPN & Device Management.

To try it without a phone, choose an iPhone simulator instead.

## Licence

Proprietary. All rights reserved. See [LICENSE](LICENSE).

---

Made by Claude.
