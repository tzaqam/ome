#!/usr/bin/env bash
set -euo pipefail

# Installed copies only accept updates signed with this key: losing it leaves them unable to update.
# Keep a backup outside this Mac.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOL="$("$ROOT/scripts/sparkle-tool.sh" generate_keys)"
"$TOOL"

echo
echo "Agrega estos secretos al repositorio en GitHub (Settings > Secrets and variables > Actions):"
echo "  OME_UPDATE_PUBLIC_KEY   la llave pública de arriba"
echo "  OME_UPDATE_PRIVATE_KEY  el contenido del archivo que crea: \"$TOOL\" -x <archivo>"
