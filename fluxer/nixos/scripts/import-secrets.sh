#!/usr/bin/env bash
# Encrypt the secrets the NixOS VM needs straight from VM 117 into sops files in
# ./secrets (recipients: .sops.yaml). Plaintext is only ever in a pipe: it is
# never written to disk here or printed. Prints key names / sizes only.
#
#   ./scripts/import-secrets.sh            # bots + backup credentials + fluxer.env stub
#   ./scripts/import-secrets.sh fluxer     # at cutover: fluxer.env from the
#                                          # compose folder (~/fluxer-container)
#
# Then deploy (see README) so sops-nix decrypts them on VM 813.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
cd "$(dirname "$0")/.."
OLD=zastra@${IP_FLUXER_OLD}
SOPS=(nix shell nixpkgs#sops -c sops)

# enc <name> <dotenv|json>   (plaintext on stdin)
enc() {
  local name=$1 fmt=$2 tmp
  tmp=$(mktemp secrets/.tmp.XXXXXX)
  if "${SOPS[@]}" encrypt --filename-override "secrets/$name" \
       --input-type "$fmt" --output-type "$fmt" /dev/stdin > "$tmp" && [ -s "$tmp" ]; then
    mv "$tmp" "secrets/$name"
    if [ "$fmt" = dotenv ]; then
      echo "  $name: $(grep -cE '^[A-Za-z_][A-Za-z0-9_]*=' "secrets/$name") keys (incl. sops metadata)"
    else
      echo "  $name: $(jq -r 'del(.sops) | keys | length' "secrets/$name") top-level keys"
    fi
  else
    rm -f "$tmp"; echo "  $name: FAILED" >&2; return 1
  fi
}

# Env of a running container on VM 117, filtered to the given variable names.
container_env() {
  local c=$1; shift
  ssh "$OLD" "docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' $c" \
    | grep -E "^($(IFS='|'; echo "$*"))="
}

case "${1:-bots}" in
bots)
  echo "== bots"
  ssh "$OLD" 'cat ~/fluxy/.env'                     | enc fluxy.env dotenv
  ssh "$OLD" 'cat ~/bifrost/.env'                   | enc bifrost.env dotenv
  ssh "$OLD" 'cat ~/PluralKit/config.json'          | enc pluralkit-config.json json
  ssh "$OLD" 'cat ~/FishingBucket/config/config.json' | enc fishingbucket-config.json json
  container_env arcane-edge-agent MANAGER_API_URL EDGE_AGENT EDGE_TRANSPORT AGENT_TOKEN \
    | enc arcane.env dotenv

  echo "== backup credentials (Fluxer's B2 key, as rclone variables)"
  # Since the move to one compose container the key lives in the data volume's secrets.env.
  ssh "$OLD" 'docker run --rm -v fluxer-data:/v:ro alpine:3 cat /v/secrets.env' \
    | grep -E '^FLUXER_S3_(ACCESS_KEY|SECRET_KEY)=' \
    | sed -e 's/^FLUXER_S3_ACCESS_KEY=/RCLONE_CONFIG_B2_ACCESS_KEY_ID=/' \
          -e 's/^FLUXER_S3_SECRET_KEY=/RCLONE_CONFIG_B2_SECRET_ACCESS_KEY=/' \
    | enc backup.env dotenv

  if [ ! -e secrets/fluxer.env ]; then
    echo "== fluxer.env stub (replaced at cutover with: $0 fluxer)"
    printf 'FLUXER_DOMAIN=chat.%s\n' "$DOMAIN_MC" | enc fluxer.env dotenv
  fi
  ;;
fluxer)
  DIR="${2:-/home/zastra/fluxer-container}"
  echo "== fluxer.env from $OLD:$DIR"
  ssh "$OLD" "cat '$DIR/fluxer.env'" | grep -vE '^[[:space:]]*$' | enc fluxer.env dotenv
  ;;
*) echo "usage: $0 [bots|fluxer [dir]]" >&2; exit 2 ;;
esac
ls -l secrets/
