# Ome

**Your Android apps, as Mac apps.** Open any app from your phone in its own Mac window, with its icon in the Dock
and in ⌘Tab, and use it with your keyboard, mouse and clipboard. No reaching for the phone, no mirroring the whole
screen.

Plug the phone in once and the apps that have no Mac version sit next to your Mac apps. The phone's own screen stays
free while they run.

[Español](README.es.md)

![Opening Google Play from the launcher and installing an app, in its own Mac window](.github/media/ome-demo.gif)

![Google Maps in a Mac window, with YouTube Music, YouTube, Galaxy Store and Google Play beside it in Stage Manager](.github/media/apps-side-by-side.png)

<p>
  <img src=".github/media/google-play.png" width="58%" alt="Google Play in a Mac window">
  <img src=".github/media/youtube-music.png" width="38%" alt="YouTube Music in a Mac window, in dark mode">
</p>

<img src=".github/media/notifications.png" width="358" alt="Calendar, Gmail and Tasks notifications from the phone in macOS Notification Center">

## What it does

- **One window per app.** Every Android app becomes a small Mac app (in `~/Applications/Ome`) that opens on its
  own virtual display on the phone. ⌘Q, ⌘W, full screen, resize, and back with ⌘[.
- **Apps open their own windows.** When an app opens another one (a link in a browser, "Open" after installing an
  APK), the new app gets its own window instead of taking over the first.
- **Drop files on an app** to send them to the phone.
- **Notifications.** The phone's notifications arrive as macOS notifications; clicking one opens its app.
- **Launcher.** ⌃⌥Space finds and opens any app on the phone. Right-click an app to mute, force stop, restart,
  clear its data or uninstall it.
- **Sound** plays on the Mac, or on the phone while a speaker or headphones are plugged into it.
- **Clipboard and volume** go through the Mac.

## Limitations

- Apps that protect their screen, such as Netflix, some banks and some login screens, show up black. Android hides
  them from any capture, and Ome doesn't get around it.
- Tested on Samsung phones only so far. If it works, or doesn't, on yours, please
  [open an issue](../../issues/new/choose).

## Requirements

- macOS 14 or later.
- An Android 12 or later phone, with USB debugging on and the Mac authorized. On Xiaomi, Redmi and POCO phones,
  also turn on **USB debugging (Security settings)**, or typing and clicking won't reach the phone.
- `adb` comes inside Ome. If one is already installed (Homebrew or the Android SDK), Ome uses that one.

## Install

1. Download `Ome-<version>.zip` from [Releases](../../releases) and unzip it.
2. Move `Ome.app` to `/Applications` and open it.
3. Ome is not notarized, so macOS says it can't verify it. Close that message, open **System Settings › Privacy &
   Security**, scroll down and click **Open Anyway**. If you'd rather use Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Ome.app
   ```

4. Open Ome again. A phone icon appears in the menu bar, and **Set up** walks through connecting the phone, authorizing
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

The GPL covers the code, not the name or the icon: a modified copy has to use a different name and icon.
