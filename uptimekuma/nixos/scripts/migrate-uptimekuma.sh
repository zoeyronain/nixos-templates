#!/usr/bin/env bash
# Move Uptime Kuma from CT 122 (Debian, /opt/uptime-kuma, root) to CT 807 (NixOS).
#
#   ./scripts/migrate-uptimekuma.sh [NEW_HOST]     # default <migrate-tmp-ip> (temporary IP)
#
# Old: uptime-kuma stopped (SQLite checkpointed on clean shutdown) and disabled.
# New: data dir streamed into /var/lib/private/uptime-kuma, owned by the
# service's DynamicUser via systemd on start. Rollback: `systemctl enable --now
# uptime-kuma` on CT 122.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
NEW="${1:-${IP_MIGRATE_TMP}}"
PVE=root@${IP_PVE}
CT=122
DEST=/var/lib/private/uptime-kuma

echo "== old: stop and disable uptime-kuma"
ssh "$PVE" "pct exec $CT -- systemctl disable --now uptime-kuma"
ssh "$PVE" "pct exec $CT -- sh -c 'ls /opt/uptime-kuma/data/kuma.db-wal 2>/dev/null && echo WAL still present || echo WAL checkpointed'"

echo "== copy data (old -> new, streamed)"
ssh "zastra@$NEW" "sudo install -d -m 0700 /var/lib/private && sudo install -d -m 0750 $DEST"
ssh "$PVE" "pct exec $CT -- tar -C /opt/uptime-kuma/data -cf - ." \
  | ssh "zastra@$NEW" "sudo tar -C $DEST --no-same-owner -xf -"

echo "== new: start uptime-kuma"
ssh "zastra@$NEW" 'sudo systemctl start uptime-kuma; for i in $(seq 1 60); do [ "$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:3001/)" != 000 ] && break; sleep 2; done; echo "http: $(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:3001/)"; systemctl is-active uptime-kuma; journalctl -u uptime-kuma --since -2min --no-pager | grep -i -E "error|migrat|listening" | tail -6 | cut -c1-200'
