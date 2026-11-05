#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Ome.app"
VERSION="${OME_VERSION:-0.1}"

"$ROOT/scripts/fetch-scrcpy-server.sh"
"$ROOT/scripts/fetch-adb.sh"
"$ROOT/scripts/build-companion.sh" >/dev/null
PKG="${OME_PACKAGE:-$ROOT}"
PRODUCT="${OME_PRODUCT:-Ome}"
swift build --package-path "$PKG" -c release --product "${PRODUCT}MenuBar"
swift build --package-path "$PKG" -c release --product "${PRODUCT}Shim"
BIN="$(swift build --package-path "$PKG" -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/${PRODUCT}MenuBar" "$APP/Contents/MacOS/Ome"
cp "$BIN/${PRODUCT}Shim" "$APP/Contents/Resources/OmeShim"
mkdir -p "$APP/Contents/Frameworks"
ditto "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Ome"
cp "$ROOT/Sources/OmeCore/Resources/scrcpy-server" "$APP/Contents/Resources/scrcpy-server"
cp "$ROOT/build/companion.apk" "$APP/Contents/Resources/companion.apk"
cp "$ROOT/build/companion.version" "$APP/Contents/Resources/companion.version"
# Google's own signature (Developer ID, hardened runtime) is kept; the app's signature seals it as a resource.
cp "$ROOT/build/adb/adb" "$APP/Contents/Resources/adb"
cp "$ROOT/build/adb/NOTICE.txt" "$APP/Contents/Resources/adb-NOTICE.txt"
cp "$ROOT/LICENSE" "$ROOT/NOTICE" "$ROOT/Resources/scrcpy-LICENSE" "$APP/Contents/Resources/"
# macOS 26 reads the layered icon from Assets.car; older versions read AppIcon.icns.
if xcrun --find actool >/dev/null 2>&1; then
    xcrun actool "$ROOT/Resources/AppIcon.icon" --compile "$APP/Contents/Resources" --platform macosx \
        --minimum-deployment-target 14.0 --app-icon AppIcon \
        --output-partial-info-plist "$ROOT/build/icon-info.plist" >/dev/null
else
    echo "warning: Xcode not found, building without the app icon" >&2
fi

UPDATER=""
if [ -n "${OME_FEED_URL:-}" ] && [ -n "${OME_UPDATE_PUBLIC_KEY:-}" ]; then
    UPDATER="<key>SUFeedURL</key><string>$OME_FEED_URL</string>
    <key>SUPublicEDKey</key><string>$OME_UPDATE_PUBLIC_KEY</string>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>dev.ome.Ome</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>es</string></array>
    <key>CFBundleName</key><string>Ome</string>
    <key>CFBundleDisplayName</key><string>Ome</string>
    <key>CFBundleExecutable</key><string>Ome</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    $UPDATER
</dict>
</plist>
PLIST

"$ROOT/scripts/sign-app.sh" "$APP" -
echo "$APP"
