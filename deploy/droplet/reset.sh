#!/usr/bin/env bash
# Erases all synced data on this server and starts over. Only for when you
# have lost every device AND your recovery key. Your devices keep their own
# copies; set up sync again afterwards from the device with the book.
set -euo pipefail
cd "$(dirname "$0")"
bash backup.sh
read -r -p "Erase all Nectar sync data on this server? Type erase: " OK
[ "$OK" = "erase" ] || { echo "Nothing changed."; exit 1; }
docker compose exec -T nectar python -m nectar_server reset --force
docker compose exec -T nectar python -m nectar_server setup-code
