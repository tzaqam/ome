#!/usr/bin/env bash
set -euo pipefail

VERSION="37.0.1"
SHA256="ee39ad5967e95c2a07f04dbcbde96b1a0c916ba376096db5d2f498b7727a5d1d"
URL="https://dl.google.com/android/repository/platform-tools_r${VERSION}-darwin.zip"
DEST="$(cd "$(dirname "$0")/.." && pwd)/build/adb"

if [ -f "$DEST/adb" ] && [ "$(cat "$DEST/VERSION" 2>/dev/null)" = "$VERSION" ]; then
    exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL "$URL" -o "$tmp/platform-tools.zip"
if [ "$(shasum -a 256 "$tmp/platform-tools.zip" | cut -d' ' -f1)" != "$SHA256" ]; then
    echo "platform-tools ${VERSION}: SHA-256 mismatch" >&2
    exit 1
fi
unzip -q "$tmp/platform-tools.zip" platform-tools/adb platform-tools/NOTICE.txt -d "$tmp"
mkdir -p "$DEST"
mv "$tmp/platform-tools/adb" "$DEST/adb"
mv "$tmp/platform-tools/NOTICE.txt" "$DEST/NOTICE.txt"
echo "$VERSION" > "$DEST/VERSION"
