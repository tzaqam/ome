#!/usr/bin/env bash
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "Uso: $0 <versión>" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Without the release key the companion would ship signed with the repo's public debug key.
if [ -n "${OME_UPDATE_PRIVATE_KEY:-}" ] && [ -z "${OME_KEYSTORE:-}" ]; then
    echo "Falta OME_KEYSTORE para firmar el companion de una versión publicable" >&2
    exit 1
fi
VERSION="$1"
APP="$ROOT/build/Ome.app"
ZIP="$ROOT/build/Ome-$VERSION.zip"

OME_VERSION="$VERSION" "$ROOT/scripts/build-app.sh" >&2

# Optional Developer ID signing and notarization. Without these variables the app stays signed ad-hoc and users
# clear the quarantine by hand (see the README).
#   OME_SIGN_IDENTITY   "Developer ID Application: Name (TEAMID)", in the login or CI keychain
#   OME_NOTARY_KEY      path to an App Store Connect API key (.p8), with
#   OME_NOTARY_KEY_ID and OME_NOTARY_ISSUER
if [ -n "${OME_SIGN_IDENTITY:-}" ]; then
    "$ROOT/scripts/sign-app.sh" "$APP" "$OME_SIGN_IDENTITY" --timestamp
fi
codesign --verify --deep --strict "$APP"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

if [ -n "${OME_SIGN_IDENTITY:-}" ] && [ -n "${OME_NOTARY_KEY:-}" ]; then
    xcrun notarytool submit "$ZIP" --key "$OME_NOTARY_KEY" --key-id "$OME_NOTARY_KEY_ID" \
        --issuer "$OME_NOTARY_ISSUER" --wait >&2
    xcrun stapler staple "$APP" >&2
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
fi

# Optional: the update feed for this version, signed so that installed copies accept it.
#   OME_UPDATE_PRIVATE_KEY  the key from scripts/make-update-key.sh
#   OME_DOWNLOAD_PREFIX     the public URL the zip ends up under, with a trailing slash
if [ -n "${OME_UPDATE_PRIVATE_KEY:-}" ]; then
    STAGE="$ROOT/build/appcast-stage"
    rm -rf "$STAGE" "$ROOT/build/appcast.xml"
    mkdir -p "$STAGE"
    cp "$ZIP" "$STAGE/"
    printf '%s' "$OME_UPDATE_PRIVATE_KEY" | "$("$ROOT/scripts/sparkle-tool.sh" generate_appcast)" --ed-key-file - \
        --download-url-prefix "${OME_DOWNLOAD_PREFIX:?falta OME_DOWNLOAD_PREFIX}" \
        -o "$ROOT/build/appcast.xml" "$STAGE" >&2
    # A key that does not match the app only earns a warning, and installed copies would reject that feed.
    if ! grep -q 'sparkle:edSignature' "$ROOT/build/appcast.xml"; then
        echo "La lista de actualizaciones quedó sin firma: revisa que las dos llaves sean del mismo par" >&2
        exit 1
    fi
fi
echo "$ZIP"
