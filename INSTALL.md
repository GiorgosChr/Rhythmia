# Installing Rhythmia

You need a Mac with **Xcode 16 or later** and this repository:

```sh
git clone git@github.com:GiorgosChr/Rhythmia.git
open Rhythmia/Rhythmia.xcodeproj
```

## macOS

1. In Xcode, choose **My Mac** as the run destination and press **⌘R**.
2. To keep the app, choose **Product → Archive**, then **Distribute App → Copy App**, and move `Rhythmia.app` to `/Applications`.

The widget needs the app signed with a team: select the **Rhythmia** and **RhythmiaWidget** targets, open **Signing & Capabilities**, and choose your team.

## iOS

1. Connect your iPhone and turn on **Developer Mode** (Settings → Privacy & Security).
2. In Xcode, select the **Rhythmia** target, open **Signing & Capabilities**, and choose your team. A free Apple ID works.
3. Choose your iPhone as the run destination and press **⌘R**.
4. The first time, trust the developer on the phone under Settings → General → VPN & Device Management.

To try it without a phone, choose an iPhone simulator instead.
