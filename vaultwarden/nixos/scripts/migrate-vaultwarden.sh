#!/usr/bin/env bash
# Move Vaultwarden data + secrets from the old community-script CT to the NixOS CT.
# Run from your workstation; everything streams through the Proxmox host, nothing
# is written locally, and secret contents are never printed.
#
#   ./scripts/migrate-vaultwarden.sh [OLD_CTID] [NEW_CTID]   # default 103 801
#
# Stops vaultwarden on the old CT (clean shutdown checkpoints the sqlite WAL).
# Restart it there if you need to roll back.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"

PVE="${PVE:-root@${IP_PVE}}"
OLD="${1:-103}"
NEW="${2:-801}"

ssh "$PVE" bash -euo pipefail -s -- "$OLD" "$NEW" <<'REMOTE'
OLD=$1 NEW=$2
STAGE=$(mktemp -d /root/vw-migrate.XXXXXX)
trap 'rm -rf "$STAGE"' EXIT

pct exec "$OLD" -- systemctl stop vaultwarden
pct exec "$OLD" -- tar -C /opt/vaultwarden -czf - data .env > "$STAGE/vw.tar.gz"
chmod 600 "$STAGE/vw.tar.gz"

pct push "$NEW" "$STAGE/vw.tar.gz" /root/vw.tar.gz --perms 0600
pct exec "$NEW" -- /run/current-system/sw/bin/bash -euo pipefail -c '
  export PATH=/run/current-system/sw/bin
  systemctl stop vaultwarden || true
  tmp=$(mktemp -d); trap "rm -rf $tmp /root/vw.tar.gz" EXIT
  tar -C "$tmp" -xzf /root/vw.tar.gz

  install -d -m 0700 -o root -g root /var/lib/secrets
  grep -v -E "^[[:space:]]*(ROCKET_TLS|ROCKET_ADDRESS|ROCKET_PORT|DATA_FOLDER|WEB_VAULT_FOLDER|WEB_VAULT_ENABLED)=" \
    "$tmp/.env" > /var/lib/secrets/vaultwarden.env || true
  chown root:root /var/lib/secrets/vaultwarden.env
  chmod 0600 /var/lib/secrets/vaultwarden.env

  rm -rf /var/lib/vaultwarden
  install -d -m 0700 -o vaultwarden -g vaultwarden /var/lib/vaultwarden
  rsync -a --chown=vaultwarden:vaultwarden "$tmp/data/" /var/lib/vaultwarden/
  rm -rf /var/lib/vaultwarden/tmp

  systemctl start vaultwarden
  for i in $(seq 1 30); do curl -fsS http://127.0.0.1:8000/alive >/dev/null 2>&1 && break; sleep 1; done
  echo "alive: $(curl -fsS http://127.0.0.1:8000/alive)"
  echo "users: $(sqlite3 /var/lib/vaultwarden/db.sqlite3 "select count(*) from users;")"
  echo "integrity: $(sqlite3 /var/lib/vaultwarden/db.sqlite3 "pragma integrity_check;")"
  if [ -f /var/lib/vaultwarden/config.json ]; then
    echo "config.json keys: $(jq -c keys /var/lib/vaultwarden/config.json)"
  fi
'
REMOTE
