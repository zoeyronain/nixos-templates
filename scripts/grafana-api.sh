#!/usr/bin/env bash
# Call the Grafana API on `monitoring` with a read-only service-account token kept in
# sops (monitoring/nixos/secrets/grafana-api-token).
#
#   scripts/grafana-api.sh /api/search?query=Fleet
#   scripts/grafana-api.sh /api/dashboards/uid/fleet-health
#   scripts/grafana-api.sh -X POST -d @query.json /api/ds/query
#
# The last argument is the path; everything before it is passed to curl as is. The
# token is decrypted here with the admin age key (~/.config/sops/age/keys.txt) and
# handed to curl on stdin, so it is never printed, never in argv and never in a file.
#
# Create the token once (Grafana > Administration > Users and access > Service
# accounts > new account, role Viewer > Add token), then from the repo root, in fish:
#   read -s -P "token: " t; and printf %s $t | sops encrypt --input-type binary \
#     --output-type binary --filename-override monitoring/nixos/secrets/grafana-api-token \
#     /dev/stdin >monitoring/nixos/secrets/grafana-api-token; set -e t
# Commit and merge it; comin then links it to /var/lib/secrets/grafana-api-token.
# Secrets go straight into sops, never only onto a host.
#
# Settings (environment):
#   GRAFANA_URL   default http://$IP_MONITORING:3000 (site-vars.sh)
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
url=${GRAFANA_URL:-http://$IP_MONITORING:3000}
secret=$root/monitoring/nixos/secrets/grafana-api-token

[ -f "$secret" ] || {
  echo "grafana-api: $secret does not exist yet (see the header of this script)" >&2
  exit 1
}
[ $# -ge 1 ] || {
  echo "usage: grafana-api.sh [curl options] /api/path" >&2
  exit 2
}

path=${*: -1}
opts=("${@:1:$#-1}")

token=$(sops --decrypt "$secret")
curl -fsS -K <(cat <<CFG
header = "Authorization: Bearer $token"
CFG
) "${opts[@]}" "$url$path"
echo
