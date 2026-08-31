#!/usr/bin/env bash
set -euo pipefail
project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
if command -v flutter >/dev/null 2>&1; then
  flutter_bin="$(command -v flutter)"
else
  flutter_bin="$project_dir/.tools/flutter/bin/flutter"
fi
export PUB_CACHE="$project_dir/.cache/pub"
cd "$project_dir/client"
exec "$flutter_bin" run -d linux "$@"
