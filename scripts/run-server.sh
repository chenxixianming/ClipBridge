#!/usr/bin/env bash
set -euo pipefail
project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
if command -v go >/dev/null 2>&1; then
  go_bin="$(command -v go)"
else
  go_bin="$project_dir/.tools/go/bin/go"
fi
export GOCACHE="$project_dir/.cache/go-build"
export CLIPBRIDGE_DB="${CLIPBRIDGE_DB:-$project_dir/data/clipbridge.json}"
cd "$project_dir/server"
exec "$go_bin" run .
