#!/usr/bin/env bash
# Move the Twingate Connector from CT 114 (Ubuntu, .deb) to CT 806 (NixOS).
#
#   ./scripts/migrate-twingate.sh [NEW_HOST]     # default <twingate-connector-ip>
#
# Same tokens, so only one may run: the old connector is stopped (and disabled)
# before the new one starts. The config is streamed old -> this workstation -> new
# and never printed. Rollback: stop the new service, `systemctl enable --now
# twingate-connector` on CT 114.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
NEW="${1:-${IP_TWINGATE_CONNECTOR}}"
PVE=root@${IP_PVE}
CT=114
SECRET=/var/lib/secrets/twingate-connector.env

echo "== old: stop and disable the connector"
ssh "$PVE" "pct exec $CT -- systemctl disable --now twingate-connector"

echo "== config -> $SECRET (not printed)"
ssh "$PVE" "pct exec $CT -- cat /etc/twingate/connector.conf" \
  | ssh "zastra@$NEW" "sudo install -m 0600 -o root -g root /dev/stdin $SECRET"
ssh "zastra@$NEW" "sudo awk -F= 'NF>1{n++} END{print \"variables:\", n}' $SECRET"

echo "== new: start the connector"
ssh "zastra@$NEW" "sudo systemctl start twingate-connector; sleep 20; systemctl is-active twingate-connector; journalctl -u twingate-connector --since -1min --no-pager | tail -8 | cut -c1-200"
