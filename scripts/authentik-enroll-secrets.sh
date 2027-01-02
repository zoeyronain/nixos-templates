#!/usr/bin/env bash
# Write secrets/authentik-agent-enroll.env (one shared enrollment token) for the hosts
# that get the authentik Agent, each encrypted to its own .sops.yaml recipients.
#
#   scripts/authentik-enroll-secrets.sh                 prompt for the token (hidden)
#   scripts/authentik-enroll-secrets.sh --from thelounge  reuse that host's token
#   scripts/authentik-enroll-secrets.sh amp pihole      only these hosts
#
# The file content is `AK_SYS_INSECURE_ENV_TOKEN=<token>`. The value is never printed;
# plaintext lives in a private temp dir (0700) and is shredded right after encryption.
# Needs the admin age key in ~/.config/sops/age/keys.txt (also for --from).
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
all=(amp bookorbit bookstack builder cache dtrack edge elasticsearch fluxer forgejo media mysql pihole postgres technitium trek twingate-connector unifi uptimekuma vaultwarden)
from=
if [ "${1:-}" = --from ]; then from=${2:?--from <host>}; shift 2; fi
hosts=("$@")
[ ${#hosts[@]} -gt 0 ] || hosts=("${all[@]}")

tmp=$(mktemp -d)
chmod 700 "$tmp"
trap 'find "$tmp" -type f -exec shred -u {} + 2>/dev/null; rm -rf "$tmp"' EXIT

if [ -n "$from" ]; then
  src="$root/$from/nixos/secrets/authentik-agent-enroll.env"
  (cd "$root/$from/nixos" && sops decrypt --input-type binary --output-type binary "$src") >"$tmp/plain"
else
  read -rsp "enrollment token: " token
  echo
  [ -n "$token" ] || { echo "empty token" >&2; exit 1; }
  printf 'AK_SYS_INSECURE_ENV_TOKEN=%s\n' "$token" >"$tmp/plain"
  unset token
fi
grep -q '^AK_SYS_INSECURE_ENV_TOKEN=.\+' "$tmp/plain" || { echo "no token in the source" >&2; exit 1; }

for h in "${hosts[@]}"; do
  d="$root/$h/nixos"
  [ -f "$d/.sops.yaml" ] || { echo "skip $h: no .sops.yaml" >&2; continue; }
  mkdir -p "$d/secrets"
  out="$d/secrets/authentik-agent-enroll.env"
  (cd "$d" && sops encrypt --input-type binary --output-type json \
    --filename-override secrets/authentik-agent-enroll.env "$tmp/plain") >"$tmp/enc"
  mv "$tmp/enc" "$out"
  echo "wrote $h"
done
