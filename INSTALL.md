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

## Syncing stats between Mac and iPhone

Stats sync through iCloud. This needs a paid Apple Developer Program membership (a free Apple ID can't use iCloud), so it is off by default.

1. Set your team on the **Rhythmia** target, as above.
2. In the **Rhythmia** target's **Build Settings**, add a user-defined setting `RHYTHMIA_CLOUD` with the value `-Cloud`. This switches to the entitlements with the iCloud container `iCloud.com.giorgoschr.Rhythmia`.
3. Build and run on both devices, signed in to the same iCloud account.

From the terminal, pass `DEVELOPMENT_TEAM=<your team> RHYTHMIA_CLOUD=-Cloud` to `xcodebuild`.
