#!/usr/bin/env bash
set -euo pipefail

# Android only accepts companion updates signed with the same key: losing this file forces every user to
# reinstall the companion. Keep a backup outside this Mac.

DEST="${1:-$HOME/.ome/ome-release.jks}"
if [ -e "$DEST" ]; then
    echo "Ya existe $DEST" >&2
    exit 1
fi
mkdir -p "$(dirname "$DEST")"
read -r -s -p "Contraseña para la llave (6+ caracteres): " PASSWORD
echo
keytool -genkeypair -keystore "$DEST" -storetype PKCS12 -alias ome -keyalg RSA -keysize 4096 -validity 36500 \
    -storepass "$PASSWORD" -dname "CN=Ome" >/dev/null 2>&1
chmod 600 "$DEST"

echo "Llave creada en $DEST"
echo
echo "Agrega estos secretos al repositorio en GitHub (Settings > Secrets and variables > Actions):"
echo "  COMPANION_KEYSTORE_BASE64   la salida de: base64 -i \"$DEST\" | pbcopy"
echo "  COMPANION_KEYSTORE_PASSWORD la contraseña que acabas de escribir"
