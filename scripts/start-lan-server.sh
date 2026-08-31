#!/bin/sh
set -eu
umask 077
base=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/clipbridge-lan"
mkdir -p "$data_dir"
chmod 700 "$data_dir"
export CLIPBRIDGE_DB="$data_dir/clipbridge.json"
export CLIPBRIDGE_ADDR="${CLIPBRIDGE_LAN_ADDR:-0.0.0.0:8788}"
export CLIPBRIDGE_REGISTRATION="${CLIPBRIDGE_LAN_REGISTRATION:-open}"
export CLIPBRIDGE_LAN_ONLY=true
exec 9>"$data_dir/server.lock"
flock -n 9 || { echo 'A LAN server is already using this data directory.' >&2; exit 1; }
echo "ClipBridge LAN server: $CLIPBRIDGE_ADDR"
echo "Database: $CLIPBRIDGE_DB"
echo 'Private LAN only. Do not configure port forwarding or a public tunnel. Ctrl+C stops the server.'
exec "$base/clipbridge-server"
