#!/usr/bin/env bash
# Copy the PDS data/secrets and nginx's non-Nix files onto the installed NixOS host.
# Run from your workstation AFTER `nixos-rebuild switch` / first boot:
#
#   ./scripts/migrate-to-edge.sh zastra@<edge-install-ip>
#
# Optional: LETSENCRYPT_TARBALL=/path/letsencrypt.tar.gz (a tar of /etc/letsencrypt
# from the old server, made with `sudo tar -czpf letsencrypt.tar.gz -C / etc/letsencrypt`)
# and WWW_TARBALL=/path/www.tar.gz (made with `sudo tar -czpf www.tar.gz -C / var/www`).
# Stop the old PDS first so the sqlite WAL files are consistent.
set -euo pipefail

TARGET="${1:?usage: $0 user@host}"
EDGE_DIR="$(cd "$(dirname "$0")/../.." && pwd)"   # .../edge
PDS_DATA="$EDGE_DIR/pds/service/data"
PDS_ENV="$EDGE_DIR/pds/pds.env"
STAGE="/tmp/edge-migrate.$$"

[ -d "$PDS_DATA/actors" ] || { echo "missing $PDS_DATA/actors" >&2; exit 1; }
[ -f "$PDS_ENV" ] || { echo "missing $PDS_ENV" >&2; exit 1; }

ssh "$TARGET" "mkdir -m 700 -p $STAGE"
rsync -a --info=progress2 "$PDS_DATA/" "$TARGET:$STAGE/pds-data/"
rsync -a "$PDS_ENV" "$TARGET:$STAGE/pds.env"
rsync -a "$EDGE_DIR/pveproxy-ssl.pem" "$EDGE_DIR/pveproxy-ssl.key" "$TARGET:$STAGE/"
[ -n "${LETSENCRYPT_TARBALL:-}" ] && rsync -a "$LETSENCRYPT_TARBALL" "$TARGET:$STAGE/letsencrypt.tar.gz"
[ -n "${WWW_TARBALL:-}" ] && rsync -a "$WWW_TARBALL" "$TARGET:$STAGE/www.tar.gz"

ssh -t "$TARGET" "sudo bash -euo pipefail -s" <<EOF
systemctl stop bluesky-pds.service || true

install -d -m 0700 -o root -g root /var/lib/secrets
install -m 0600 -o root -g root $STAGE/pds.env /var/lib/secrets/pds.env

install -d -m 0755 -o pds -g pds /var/lib/pds
rsync -a --chown=pds:pds $STAGE/pds-data/ /var/lib/pds/

install -m 0644 -o root -g nginx $STAGE/pveproxy-ssl.pem /etc/nginx/pveproxy-ssl.pem
install -m 0640 -o root -g nginx $STAGE/pveproxy-ssl.key /etc/nginx/pveproxy-ssl.key

[ -f $STAGE/letsencrypt.tar.gz ] && tar -xzpf $STAGE/letsencrypt.tar.gz -C /
[ -f $STAGE/www.tar.gz ] && tar -xzpf $STAGE/www.tar.gz -C /

rm -rf $STAGE

systemctl restart nginx-prereqs.service
systemctl start bluesky-pds.service
nginx -t -c /etc/nginx/nginx.conf && systemctl reload-or-restart nginx.service
sleep 3
curl -fsS http://127.0.0.1:3002/xrpc/_health && echo
EOF
