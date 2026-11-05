#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ANDROID_DIR="$ROOT/android"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME_17:-$(/usr/libexec/java_home -v 17)}"

if [ ! -x "$ANDROID_DIR/gradlew" ]; then
    GRADLE="$(ls "$HOME"/.gradle/wrapper/dists/gradle-9.4.1-bin/*/gradle-9.4.1/bin/gradle 2>/dev/null | head -1)"
    if [ -z "$GRADLE" ]; then
        echo "Falta Gradle 9.4.1 para generar el wrapper" >&2
        exit 1
    fi
    (cd "$ANDROID_DIR" && "$GRADLE" wrapper --gradle-version 9.4.1 --quiet)
fi

if [ -n "${OME_KEYSTORE:-}" ]; then
    (cd "$ANDROID_DIR" && ./gradlew --quiet assembleRelease)
    APK="$ANDROID_DIR/app/build/outputs/apk/release/app-release.apk"
else
    (cd "$ANDROID_DIR" && ./gradlew --quiet assembleDebug)
    APK="$ANDROID_DIR/app/build/outputs/apk/debug/app-debug.apk"
fi
mkdir -p "$ROOT/build"
cp "$APK" "$ROOT/build/companion.apk"
grep -E '^\s*versionCode\s*=' "$ANDROID_DIR/app/build.gradle.kts" | grep -oE '[0-9]+' > "$ROOT/build/companion.version"
echo "$ROOT/build/companion.apk"
