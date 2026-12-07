#!/usr/bin/env bash
# Upload one CycloneDX SBOM per NixOS host to Dependency-Track (dtrack/nixos).
#
#   scripts/sbom-upload.sh [host ...]     default: every host cache-build has built
#
# For each host: sbomnix lists the runtime closure of the system cache-build built
# (~/.cache/nixos-cache-build/out/<host>, exactly what `built` deploys) and the file
# is uploaded as project <host>, version `nixos` (created on first upload; each
# upload replaces that project's components). cache-build.sh starts this as its own
# systemd user unit after it has moved `built`, so a failure here never holds up a
# deploy: see `journalctl --user -u 'sbom-upload-*'`.
#
# amp is system-only: its Minecraft side (the AMP panel and the game servers' Java
# runtimes) is dropped from its SBOM; the servers and plugins under /var/lib were
# never in the closure (`exclude` below).
#
# Settings (environment):
#   DTRACK_URL           default https://dtrack.$DOMAIN_LAB (site-vars.sh)
#   DTRACK_API_KEY_FILE  default ~/.config/nixos-cache-build/dtrack-api-key (0600):
#                        key of the Dependency-Track team `cache-build`
#                        (BOM_UPLOAD + PROJECT_CREATION_UPLOAD); sent via curl's
#                        stdin config, never on the command line
#   OUT_DIR              default ~/.cache/nixos-cache-build/out
#   SBOM_DIR             keep the generated files here (default: a temp dir, removed)
#   DRY_RUN=1            generate (and filter) only; no key needed, nothing uploaded
#
# Exit status 1 if any host failed; the others are still done.
set -euo pipefail

self=$(cd "$(dirname "$0")" && pwd)
repo=$(dirname "$self")
# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
url=${DTRACK_URL:-https://dtrack.$DOMAIN_LAB}
key_file=${DTRACK_API_KEY_FILE:-$HOME/.config/nixos-cache-build/dtrack-api-key}
out_dir=${OUT_DIR:-$HOME/.cache/nixos-cache-build/out}
dry=${DRY_RUN:-0}

# Components dropped per host (regex on the CycloneDX component name).
declare -A exclude=(
  [amp]='^(ampinstmgr|corretto[0-9]+)(-|$)'
)

if [ "$dry" != 1 ] && [ ! -r "$key_file" ]; then
  echo "error: no API key at $key_file (Dependency-Track team cache-build)" >&2
  exit 1
fi

if [ $# -gt 0 ]; then
  hosts=("$@")
else
  hosts=()
  for l in "$out_dir"/*; do
    [ -L "$l" ] && hosts+=("$(basename "$l")")
  done
  # The VM hosts' pinned kernels are not hosts.
  if [ ${#hosts[@]} -gt 0 ]; then
    mapfile -t hosts < <(printf '%s\n' "${hosts[@]}" | grep -v -E -- '-kernel(-modules)?$' || true)
  fi
fi
if [ ${#hosts[@]} -eq 0 ]; then
  echo "error: no hosts (no built systems in $out_dir)" >&2
  exit 1
fi

if [ -n "${SBOM_DIR:-}" ]; then
  dir=$SBOM_DIR
  mkdir -p "$dir"
else
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' EXIT
fi

# sbomnix from the repo's own nixpkgs pin, so it moves with the weekly updates.
NIX_CONFIG="access-tokens = github.com=$(gh auth token)
experimental-features = nix-command flakes${NIX_CONFIG:+
$NIX_CONFIG}"
export NIX_CONFIG
sbomnix=$(nix build --no-link --print-out-paths \
  "$repo/cache/nixos#nixosConfigurations.cache.pkgs.sbomnix")/bin/sbomnix

# curl with the API key from stdin (config file syntax), never on argv.
api() { # api <curl args...>
  printf 'header = "X-Api-Key: %s"\n' "$(cat "$key_file")" |
    curl -sS --fail-with-body --connect-timeout 10 -K - "$@"
}

upload() { # upload <host> <file> -> prints the component count, or fails
  local h=$1 f=$2 resp token status i
  resp=$(api --max-time 300 -X POST "$url/api/v1/bom" \
    -F "projectName=$h" -F projectVersion=nixos -F autoCreate=true -F "bom=@$f") || return 1
  token=$(jq -r '.token // empty' <<<"$resp")
  [ -n "$token" ] || { echo "no token in response" >&2; return 1; }
  # Wait for processing (v5: status PENDING/RUNNING/COMPLETED/FAILED; v4: processing).
  for i in $(seq 1 120); do
    status=$(api --max-time 30 "$url/api/v1/event/token/$token" |
      jq -r 'if .status then .status elif .processing == false then "COMPLETED" else "RUNNING" end') || return 1
    case $status in
      COMPLETED) return 0 ;;
      FAILED | NOT_FOUND) echo "processing $status" >&2; return 1 ;;
    esac
    [ "$i" -lt 120 ] && sleep 5
  done
  echo "processing still $status after 10 min" >&2
  return 1
}

failed=()
for h in "${hosts[@]}"; do
  sys=$out_dir/$h
  f=$dir/$h.cdx.json
  if [ ! -e "$sys" ]; then
    echo "$h: FAILED (no built system at $sys)"
    failed+=("$h")
    continue
  fi
  if ! (cd "$dir" && "$sbomnix" "$(readlink -f "$sys")" --cdx "$f" >"$dir/$h.log" 2>&1); then
    echo "$h: FAILED (sbomnix, see $dir/$h.log)"
    failed+=("$h")
    continue
  fi
  if [ -n "${exclude[$h]:-}" ]; then
    # Drop the components and every dependency edge that points at them.
    jq --arg re "${exclude[$h]}" '
      ([.components[] | select(.name | test($re)) | ."bom-ref"]) as $drop
      | .components |= map(select(."bom-ref" as $r | $drop | index($r) | not))
      | .dependencies |= (map(select(.ref as $r | $drop | index($r) | not)
          | if .dependsOn then .dependsOn |= map(select(. as $d | $drop | index($d) | not)) else . end))
    ' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
    echo "$h: excluded components matching ${exclude[$h]}" >>"$dir/$h.log"
  fi
  n=$(jq '.components | length' "$f")
  if [ "$dry" = 1 ]; then
    echo "$h: $n components (dry run, $f)"
    continue
  fi
  if err=$(upload "$h" "$f" 2>&1); then
    echo "$h: uploaded ($n components)"
  else
    echo "$h: FAILED (${err:-upload error})" | head -c 400
    echo
    failed+=("$h")
  fi
done

if [ ${#failed[@]} -gt 0 ]; then
  echo "failed: ${failed[*]}"
  exit 1
fi
