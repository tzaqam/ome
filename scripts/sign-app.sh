#!/usr/bin/env bash
set -euo pipefail

# Signs Ome.app innermost first, as the hardened runtime and notarization require.
# usage: sign-app.sh <app> <identity, or - for ad-hoc> [extra codesign flags]

APP="$1"
IDENTITY="$2"
shift 2
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
SIGN=(codesign --force --options runtime --sign "$IDENTITY" "$@")

"${SIGN[@]}" "$APP/Contents/Resources/OmeShim"
"${SIGN[@]}" "$SPARKLE/XPCServices/Installer.xpc"
"${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
"${SIGN[@]}" "$SPARKLE/Autoupdate"
"${SIGN[@]}" "$SPARKLE/Updater.app"
"${SIGN[@]}" "$APP/Contents/Frameworks/Sparkle.framework"
# Library validation needs a Team ID, which ad-hoc signatures lack, so only ad-hoc builds may load the framework without one.
if [ "$IDENTITY" = "-" ]; then
    SIGN+=(--entitlements "$(cd "$(dirname "$0")/.." && pwd)/Resources/adhoc.entitlements")
fi
"${SIGN[@]}" "$APP"
