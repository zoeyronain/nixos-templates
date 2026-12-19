#!/usr/bin/env bash
# Call the Grafana API with a read-only service-account token, on the monitoring host.
#
#   scripts/grafana-api.sh /api/search?query=Fleet
#   scripts/grafana-api.sh /api/dashboards/uid/fleet-health
#   scripts/grafana-api.sh -X POST -H 'Content-Type: application/json' -d '{"queries":[]}' /api/ds/query
#
# The last argument is the path; everything before it is passed to curl as is.
#
# Nothing is decrypted on this machine. The token is a sops secret
# (monitoring/nixos/secrets/grafana-api-token) that sops-nix decrypts on the host to
# /var/lib/secrets/grafana-api-token (root 0600). This script runs curl there over ssh
# as root, against localhost:3000, and hands the token to curl on stdin, so it is never
# printed and never in a command line.
#
# Create the token once (Grafana > Administration > Users and access > Service
# accounts > new account, role Viewer > Add token), then from the repo root, in fish:
#   cd monitoring/nixos; and read -s -P "token: " t; and printf %s $t | sops encrypt --input-type binary --output-type binary --filename-override secrets/grafana-api-token /dev/stdin >secrets/grafana-api-token; set -e t; cd ../..
# Commit and merge it; comin then installs it on the host.
# Secrets go straight into sops, never only onto a host.
#
# Settings (environment):
#   GRAFANA_HOST   ssh name of the monitoring host (default monitoring, see ssh-config.sh)
set -euo pipefail

host=${GRAFANA_HOST:-monitoring-emrg}

[ $# -ge 1 ] || {
  echo "usage: grafana-api.sh [curl options] /api/path" >&2
  exit 2
}

args=$(printf '%q ' "$@")

# shellcheck disable=SC2029 # $args is meant to expand here, already shell-quoted
ssh -o BatchMode=yes "$host" "sudo bash -s -- $args" <<'REMOTE'
set -euo pipefail
file=/var/lib/secrets/grafana-api-token
[ -s "$file" ] || { echo "grafana-api: $file is missing on this host" >&2; exit 1; }
path=${*: -1}
opts=("${@:1:$#-1}")
curl -fsS -K <(cat <<CFG
header = "Authorization: Bearer $(cat "$file")"
CFG
) "${opts[@]}" "http://127.0.0.1:3000$path"
echo
REMOTE
