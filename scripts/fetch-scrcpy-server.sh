#!/usr/bin/env bash
set -euo pipefail

VERSION="5.0.1"
SHA256="764eb6f79811d5211fe9df341120882ba9994c7a61b897d7bf3fb662e53bc536"
URL="https://github.com/Genymobile/scrcpy/releases/download/v${VERSION}/scrcpy-server-v${VERSION}"
DEST="$(cd "$(dirname "$0")/.." && pwd)/Sources/OmeCore/Resources/scrcpy-server"

matches() {
    [ -f "$1" ] && [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$SHA256" ]
}

if matches "$DEST"; then
    exit 0
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
curl -fsSL "$URL" -o "$tmp"
if ! matches "$tmp"; then
    echo "scrcpy-server v${VERSION}: SHA-256 mismatch" >&2
    exit 1
fi
mkdir -p "$(dirname "$DEST")"
chmod 644 "$tmp"
mv "$tmp" "$DEST"
trap - EXIT
