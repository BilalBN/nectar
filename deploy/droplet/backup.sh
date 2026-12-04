#!/usr/bin/env bash
# Copies the (already encrypted) sync data; keeps the last 14.
#   bash ~/nectar/deploy/droplet/backup.sh
set -euo pipefail
cd "$(dirname "$0")"
STAMP=$(date +%Y-%m-%d-%H%M)
docker compose exec -T nectar python -m nectar_server backup "/data/backups/nectar-$STAMP.db"
ls -1t /var/lib/nectar/backups/nectar-*.db | tail -n +15 | xargs -r rm --
echo "$(date) backup ok: nectar-$STAMP.db"
