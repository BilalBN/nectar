#!/usr/bin/env bash
# Runs the sync server on this Mac for a quick test, from a copy kept
# outside the code folder (~/Nectar-Project/server).
#   bash tools/test-server.sh          # then use http://localhost:8740
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
RUN=~/Nectar-Project/server
mkdir -p "$RUN"
rsync -a --delete --exclude data --exclude .venv "$HERE/server/" "$RUN/"
cd "$RUN"
[ -d .venv ] || python3 -m venv .venv
.venv/bin/pip install -q -r requirements.txt
export NECTAR_DATA="$RUN/data"
.venv/bin/python -m nectar_server setup-code
echo "Server: http://localhost:8740   (Ctrl+C to stop)"
exec .venv/bin/python -m nectar_server serve --host 127.0.0.1 --port 8740
