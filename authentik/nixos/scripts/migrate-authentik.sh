#!/usr/bin/env bash
# Migrate authentik from the Docker Compose install on CT 142 to the NixOS CT 805.
#
#   ./scripts/migrate-authentik.sh prepare [NEW_HOST]   # no downtime: pull the images
#   ./scripts/migrate-authentik.sh cutover [NEW_HOST]   # downtime starts here
#
# NEW_HOST defaults to <authentik-tmp-ip>, the temporary IP CT 805 uses until CT 142
# is shut down and CT 805 takes over <authentik-ip>.
#
# Needs: ssh root@pve (CT 142 is reached with `pct exec`, so nothing is installed
# on it) and ssh as zastra with passwordless sudo on CT 805. Secrets and the
# database dump are streamed old -> this workstation -> new; nothing is written
# to disk here and no secret is printed.
#
# cutover:
#   old: stop authentik server, worker and LDAP outpost (postgres stays up for the dump;
#        rollback = `docker compose up -d` in /root on CT 142)
#   new: secrets from the old containers' settings -> /var/lib/secrets/*.env
#        pg_dump (custom format) -> kept in /var/backup and restored into PostgreSQL 16
#        /root/{data,certs,custom-templates} -> /var/lib/authentik/
#        outposts switched to manual deployment (no Docker socket on NixOS)
#        start: db password, server, worker, then the LDAP outpost
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"

PHASE="${1:?usage: $0 prepare|cutover [NEW_HOST]}"
NEW="${2:-${IP_AUTHENTIK_TMP}}"
PVE=root@${IP_PVE}
CT=142
FLAKE="$(cd "$(dirname "$0")/.." && pwd)"

old() { ssh "$PVE" "pct exec $CT -- $*"; }
new() { ssh "zastra@$NEW" "$@"; }
image() { nix eval --raw "$FLAKE#nixosConfigurations.authentik.config.virtualisation.oci-containers.containers.$1.image"; }

case "$PHASE" in
prepare)
  for c in authentik-server authentik-ldap; do
    img=$(image "$c")
    echo "== pull $img"
    new "sudo podman pull -q '$img'"
  done
  ;;

cutover)
  echo "== old: stop authentik (server, worker, LDAP outpost)"
  old docker stop root-server-1 root-worker-1 ak-outpost-ldap

  echo "== secrets (streamed, not printed)"
  # Only the secret values; everything non-secret is in modules/authentik.nix.
  old docker inspect root-server-1 --format "'{{range .Config.Env}}{{println .}}{{end}}'" \
    | grep -E '^AUTHENTIK_(SECRET_KEY|POSTGRESQL__PASSWORD|EMAIL__USERNAME|EMAIL__PASSWORD)=' \
    | new "sudo install -m 0600 -o root -g root /dev/stdin /var/lib/secrets/authentik.env"
  old docker inspect ak-outpost-ldap --format "'{{range .Config.Env}}{{println .}}{{end}}'" \
    | grep -E '^AUTHENTIK_TOKEN=' \
    | new "sudo install -m 0600 -o root -g root /dev/stdin /var/lib/secrets/authentik-ldap.env"
  new "sudo sh -c 'for f in /var/lib/secrets/authentik.env /var/lib/secrets/authentik-ldap.env; do printf \"%s: %s variables\n\" \$f \$(grep -c = \$f); done'"

  echo "== database: dump old, keep a copy, restore into PostgreSQL 16"
  new "sudo -u postgres psql -q -v ON_ERROR_STOP=1 -c 'DROP DATABASE IF EXISTS authentik;' -c 'CREATE DATABASE authentik OWNER authentik;'"
  old docker exec root-postgresql-1 sh -c "'pg_dump -U \"\$POSTGRES_USER\" -d \"\$POSTGRES_DB\" -Fc'" \
    | new "sudo install -d -m 0700 /var/backup && sudo tee /var/backup/authentik-ct142-2026-12-03.dump >/dev/null && sudo cat /var/backup/authentik-ct142-2026-12-03.dump | sudo -u postgres pg_restore --no-owner --no-acl --role=authentik --exit-on-error -d authentik"

  echo "== files: data, certs, custom-templates"
  old tar -C /root -cf - data certs custom-templates \
    | new "sudo tar -C /var/lib/authentik --numeric-owner -xf -"

  echo "== outposts: manual deployment (deployed by NixOS, no Docker socket)"
  new "sudo -u postgres psql -q -d authentik -c 'UPDATE authentik_outposts_outpost SET service_connection_id = NULL;'"

  echo "== new: start authentik"
  new "sudo systemctl start authentik-db-password podman-authentik-server podman-authentik-worker"
  new 'for i in $(seq 1 90); do [ "$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:9000/-/health/ready/)" = 200 ] && break; sleep 5; done; echo "ready: $(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:9000/-/health/ready/)"'
  new "sudo systemctl start podman-authentik-ldap"

  echo "== check"
  new 'echo "users: $(sudo -u postgres psql -At -d authentik -c "select count(*) from authentik_core_user")"; sudo podman ps --format "{{.Names}} {{.Status}}"; ss -ltn | awk "NR>1{print \$4}" | grep -E ":(389|636|9000|9443|9300)\$" | sort -u'
  ;;
*)
  echo "unknown phase: $PHASE" >&2
  exit 2
  ;;
esac
