#!/usr/bin/env bash
# First deployment of a template from this machine (comin takes over afterwards):
#   scripts/deploy.sh <template> [switch|test|boot|dry-activate]   (default: switch)
#
# Builds locally and activates on the host over SSH as $SSH_USER (default zastra,
# passwordless sudo). Run scripts/pull-secrets.sh <template> first, and commit +
# push, so the host and comin agree on what is deployed.
set -euo pipefail
t="${1:?usage: $0 <template> [switch|test|boot|dry-activate]}"
action="${2:-switch}"
cd "$(dirname "$0")/.."
[ -f "$t/nixos/flake.nix" ] || { echo "no template $t" >&2; exit 1; }
# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
var="IP_$(tr 'a-z-' 'A-Z_' <<<"$t")"
ip="${!var:?no address for $t in site-vars.sh ($var)}"

if [ "$t" != fluxer ] && [ ! -s "$t/nixos/secrets/nix-access-tokens" ]; then
  echo "warning: $t has no secrets/nix-access-tokens - comin on the host will not be able to fetch the private site input" >&2
fi

# Inside a git repo a flake only sees tracked files: new secrets must be added.
if git status --porcelain -- "$t/nixos" | grep -q '^??'; then
  echo "error: untracked files in $t/nixos (git add them, e.g. new secrets):" >&2
  git status --porcelain -- "$t/nixos" | grep '^??' >&2
  exit 1
fi

NIX_CONFIG="access-tokens = github.com=$(gh auth token)
experimental-features = nix-command flakes${NIX_CONFIG:+
$NIX_CONFIG}"
export NIX_CONFIG
if command -v nixos-rebuild >/dev/null 2>&1; then
  rebuild=(nixos-rebuild)
else
  rebuild=(nix run nixpkgs#nixos-rebuild-ng --)
fi
exec "${rebuild[@]}" "$action" --flake "$PWD/$t/nixos#$t" \
  --target-host "${SSH_USER:-zastra}@$ip" --sudo
