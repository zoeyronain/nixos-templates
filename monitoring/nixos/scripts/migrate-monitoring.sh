#!/usr/bin/env bash
# Move Prometheus TSDB, Grafana data and the secrets from the old community-script
# CTs into the NixOS monitoring CT. Runs from your workstation; everything goes
# through the Proxmox host, nothing is written locally, secrets are never printed.
#
#   ./scripts/migrate-monitoring.sh [NEW_CTID]          # default 803
#
# The old CTs (101 prometheus, 107 grafana, 110 prometheus-pve-exporter) must be
# STOPPED: their root filesystems are read through `pct mount`, which also keeps
# the Prometheus TSDB and grafana.db consistent.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"

PVE="${PVE:-root@${IP_PVE}}"
NEW="${1:-803}"

ssh "$PVE" bash -euo pipefail -s -- "$NEW" <<'REMOTE'
NEW=$1
PROM=101 GRAF=107 EXP=110
STAGE=$(mktemp -d /root/mon-migrate.XXXXXX)
chmod 700 "$STAGE"
cleanup() {
  for id in $PROM $GRAF $EXP; do pct unmount "$id" 2>/dev/null || true; done
  rm -rf "$STAGE"
}
trap cleanup EXIT

for id in $PROM $GRAF $EXP; do
  [ "$(pct status "$id")" = "status: stopped" ] || { echo "CT $id is not stopped" >&2; exit 1; }
  pct mount "$id" >/dev/null
done
root() { echo "/var/lib/lxc/$1/rootfs"; }

# Prometheus TSDB (blocks, chunks_head, wal); skip the lock/query log.
tar -C "$(root $PROM)/var/lib/prometheus" --numeric-owner \
  --exclude=./lock --exclude=./queries.active -czf "$STAGE/prometheus.tar.gz" .
# Grafana state; plugins-bundled ships with the package.
tar -C "$(root $GRAF)/var/lib/grafana" --numeric-owner \
  --exclude=./plugins-bundled -czf "$STAGE/grafana.tar.gz" .
# Secrets.
install -m 0600 "$(root $EXP)/opt/prometheus-pve-exporter/pve.yml" "$STAGE/pve.yml"
sed -n '/job_name: "uptime"/,/job_name:/ s/^[[:space:]]*password:[[:space:]]*//p' \
  "$(root $PROM)/etc/prometheus/prometheus.yml" | tr -d '\n' > "$STAGE/uptime-password"
chmod 0600 "$STAGE/uptime-password"
[ -s "$STAGE/uptime-password" ] || { echo "uptime password not found" >&2; exit 1; }

for f in prometheus.tar.gz grafana.tar.gz pve.yml uptime-password; do
  pct push "$NEW" "$STAGE/$f" "/root/$f" --perms 0600
done

pct exec "$NEW" -- /run/current-system/sw/bin/bash -euo pipefail -c '
  export PATH=/run/current-system/sw/bin
  systemctl stop grafana prometheus prometheus-pve-exporter 2>/dev/null || true
  trap "rm -f /root/prometheus.tar.gz /root/grafana.tar.gz /root/pve.yml /root/uptime-password" EXIT

  install -d -m 0700 -o root -g root /var/lib/secrets
  install -m 0600 -o root -g root /root/pve.yml /var/lib/secrets/pve.yml
  install -m 0600 -o root -g root /root/uptime-password /var/lib/secrets/prometheus-uptime-password
  # Grafana built-in default secret_key, which the old instance used (public value).
  (umask 077; printf %s SW2YcwTIb9zpOOhoPsMm > /var/lib/secrets/grafana-secret-key)

  rm -rf /var/lib/prometheus2/data
  install -d -m 0700 -o prometheus -g prometheus /var/lib/prometheus2 /var/lib/prometheus2/data
  tar --no-same-owner -C /var/lib/prometheus2/data -xzf /root/prometheus.tar.gz
  chown -R prometheus:prometheus /var/lib/prometheus2

  rm -rf /var/lib/grafana
  install -d -m 0700 -o grafana -g grafana /var/lib/grafana
  tar --no-same-owner -C /var/lib/grafana -xzf /root/grafana.tar.gz
  chown -R grafana:grafana /var/lib/grafana

  systemctl start prometheus-pve-exporter prometheus grafana
  for i in $(seq 1 60); do
    curl -fsS http://127.0.0.1:9090/-/ready >/dev/null 2>&1 &&
      curl -fsS http://127.0.0.1:3000/api/health >/dev/null 2>&1 && break
    sleep 2
  done
  for u in prometheus-pve-exporter prometheus grafana; do echo "$u: $(systemctl is-active $u)"; done
  echo "prometheus ready: $(curl -s http://127.0.0.1:9090/-/ready)"
  echo "grafana health: $(curl -s http://127.0.0.1:3000/api/health | tr -d "\n ")"
  echo "tsdb blocks: $(ls -d /var/lib/prometheus2/data/01* | wc -l)"
  echo "grafana integrity: $(sqlite3 /var/lib/grafana/grafana.db "pragma integrity_check;")"
  echo "dashboards: $(sqlite3 /var/lib/grafana/grafana.db "select count(*) from dashboard;")"
  echo "datasources:"; sqlite3 /var/lib/grafana/grafana.db "select name, type, url from data_source;"
'
REMOTE
