#!/usr/bin/env bash
# Installs the Nectar sync server next to Comb on this droplet.
#   bash ~/nectar/deploy/droplet/setup.sh nectar.gridnovatech.in
# Safe to run again (e.g. after a Comb update).
set -euo pipefail
cd "$(dirname "$0")"
DOMAIN=${1:-}
[ -n "$DOMAIN" ] || { echo "Usage: bash setup.sh nectar.yourdomain.com"; exit 1; }
[ "$(id -u)" = 0 ] || { echo "Run as root."; exit 1; }
command -v docker >/dev/null || { echo "Docker isn't installed. Set up Comb first."; exit 1; }

echo "==> Finding Comb's Caddy"
CADDY=$(docker ps --format '{{.Names}}' | grep -i caddy | head -1 || true)
[ -n "$CADDY" ] || { echo "No running Caddy container found. Is Comb running? (cd ~/comb/deploy/droplet && docker compose ps)"; exit 1; }
EDGE=$(docker inspect -f '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$CADDY" | awk '{print $1}')
echo "    Caddy: $CADDY  network: $EDGE"
echo "EDGE_NETWORK=$EDGE" > .env

echo "==> Data folder /var/lib/nectar"
mkdir -p /var/lib/nectar/backups
chown -R 10001:10001 /var/lib/nectar

echo "==> Building and starting the Nectar container"
docker compose up -d --build

echo "==> Adding $DOMAIN to Caddy"
CF=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/etc/caddy/Caddyfile"}}{{.Source}}{{end}}{{end}}' "$CADDY")
if [ -z "$CF" ]; then
  DIR=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/etc/caddy"}}{{.Source}}{{end}}{{end}}' "$CADDY")
  [ -n "$DIR" ] && CF="$DIR/Caddyfile"
fi
[ -n "$CF" ] && [ -f "$CF" ] || { echo "Couldn't find Caddy's Caddyfile on this machine. Paste the output of: docker inspect $CADDY"; exit 1; }
if grep -q "^$DOMAIN" "$CF"; then
  echo "    Already there."
else
  cp "$CF" "$CF.before-nectar"
  cat >> "$CF" <<CADDY

# Nectar sync (added by nectar/deploy/droplet/setup.sh)
$DOMAIN {
	encode zstd gzip
	request_body {
		max_size 10MB
	}
	reverse_proxy nectar-sync:8000
}
CADDY
  echo "    Added. (Old file kept as $CF.before-nectar)"
fi
docker exec "$CADDY" caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile

echo "==> Nightly backup at 02:45 (keeps 14)"
cat > /etc/cron.d/nectar-backup <<CRON
45 2 * * * root cd $(pwd) && bash backup.sh >> /var/log/nectar-backup.log 2>&1
CRON

echo "==> Waiting for https://$DOMAIN (the certificate can take a minute)"
for i in $(seq 1 30); do
  if curl -fsS "https://$DOMAIN/v1/health" >/dev/null 2>&1; then OK=1; break; fi
  sleep 4
done
[ "${OK:-0}" = 1 ] || { echo "!! https://$DOMAIN isn't answering yet. Check the DNS A record points here, then run this again."; exit 1; }
echo "    https://$DOMAIN/v1/health is OK"

echo
docker compose exec -T nectar python -m nectar_server setup-code
echo
echo "Next: in Nectar on your Mac, Settings → Sync → Set up sync."
echo "  Server: https://$DOMAIN"
