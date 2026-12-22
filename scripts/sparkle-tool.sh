#!/usr/bin/env bash
set -euo pipefail

# usage: sparkle-tool.sh <generate_keys|generate_appcast|sign_update>

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
swift package --package-path "$ROOT" resolve >/dev/null 2>&1
find "$ROOT/.build/artifacts" -type f -path "*/bin/$1" -print -quit | grep .
