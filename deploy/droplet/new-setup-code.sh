#!/usr/bin/env bash
# A new one-time code to sign in a device when none of your devices can
# make a join code (e.g. you lost them all). You'll also need your
# recovery key to read your data.
set -euo pipefail
cd "$(dirname "$0")"
docker compose exec -T nectar python -m nectar_server setup-code
