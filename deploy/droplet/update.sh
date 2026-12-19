#!/usr/bin/env bash
# Updates the Nectar sync server to the latest code. Your data is untouched.
#   bash ~/nectar/deploy/droplet/update.sh
set -euo pipefail
cd "$(dirname "$0")"
git -C ../.. pull --ff-only
docker compose up -d --build
docker compose ps
