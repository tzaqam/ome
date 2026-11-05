# Ome

Your Android apps, as Mac apps. Each app on the phone opens in its own native macOS window, with its own icon in
the Dock and in ⌘Tab, and you use it with the Mac's keyboard, mouse and clipboard. Made to give a second life to a
phone with a broken screen, or one that is no longer your main phone, now that Samsung DeX for PC is gone.

[Español](README.es.md)

## What it does

- **One window per app.** Every Android app becomes a small Mac app (in `~/Applications/Ome`) that opens on its
  own virtual display on the phone. ⌘Q, ⌘W, full screen, resize, and back with ⌘[.
- **Apps open their own windows.** When an app opens another one (a link in a browser, "Open" after installing an
  APK), the new app gets its own window instead of taking over the first.
- **Drop files on an app** to send them to the phone.
- **Notifications.** The phone's notifications arrive as macOS notifications; clicking one opens its app.
- **Launcher.** ⌃⌥Space finds and opens any app on the phone. Right-click an app to mute, force stop, restart,
  clear its data or uninstall it.
- **Audio, clipboard and volume** go through the Mac.

## Requirements

- macOS 14 or later.
- An Android 12 or later phone, with USB debugging on and the Mac authorized.
- `adb` comes inside Ome. If one is already installed (Homebrew or the Android SDK), Ome uses that one.

## Install

1. Download `Ome-<version>.zip` from [Releases](../../releases) and unzip it.
2. Move `Ome.app` to `/Applications`.
3. Ome is not notarized, so macOS blocks it the first time. Remove the quarantine flag:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Ome.app
   ```

4. Open Ome. A phone icon appears in the menu bar, and **Set up** walks through connecting the phone, authorizing
   the Mac, the companion app and notification permissions.

Each version is signed again, so macOS may ask for the notification permission again after an update.

## Privacy

Everything stays between your Mac and your phone, over the USB cable. Ome has no servers, no accounts and no
analytics. It only goes online to check GitHub for updates, if you agree, and sends nothing about you or your phone.
The companion app on the phone reads notifications and the app list
only to show them on the Mac, and sends them nowhere else.

## How it works

Ome runs [scrcpy-server](https://github.com/Genymobile/scrcpy) on the phone and creates one virtual display per
window, so each app runs at the window's size and the phone's own screen stays free. A small companion app on the
phone (installed by Ome through `adb`) sends notifications, the app list with icons, and volume changes. The
Mac side is Swift and AppKit; video is decoded with VideoToolbox.

## Build

```bash
scripts/fetch-scrcpy-server.sh
swift build
swift test
scripts/build-app.sh          # build/Ome.app, with the companion APK inside
open build/Ome.app
```

Building the companion needs the Android SDK in `~/Library/Android/sdk` and JDK 17. Development builds sign it with
the debug key in `android/app`; that key is public and never signs a release.

For quick tests with a phone connected:

```bash
swift run ome-dev devices
swift run ome-dev apps
swift run ome-dev open com.android.settings
```

## License

GPL-3.0. Includes [Sparkle](https://sparkle-project.org) (MIT) and [scrcpy-server](https://github.com/Genymobile/scrcpy) (Apache 2.0), unmodified.
Includes `adb` from Google's Android SDK Platform-Tools, unmodified. All the licenses and notices are in `Ome.app/Contents/Resources`.
Android is a trademark of Google LLC; Ome is not affiliated with Google or Samsung.
