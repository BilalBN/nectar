#!/usr/bin/env bash
# Updates the Nectar sync server to the latest code. Your data is untouched.
#   bash ~/nectar/deploy/droplet/update.sh
set -euo pipefail
cd "$(dirname "$0")"
# Always the main branch, whatever was checked out before.
git -C ../.. fetch origin
git -C ../.. checkout main 2>/dev/null || git -C ../.. checkout -b main origin/main
git -C ../.. pull --ff-only origin main
docker compose up -d --build
docker compose ps
