#!/usr/bin/env bash
# After pushing a change to the private nixos-site repo: point every template's
# flake.lock at the new revision. Commit the lock files and push; comin rolls out.
#   scripts/bump-site.sh [template ...]
set -euo pipefail
cd "$(dirname "$0")/.."
# Nix needs a token to fetch the private input; reuse the GitHub CLI's.
NIX_CONFIG="access-tokens = github.com=$(gh auth token)
experimental-features = nix-command flakes${NIX_CONFIG:+
$NIX_CONFIG}"
export NIX_CONFIG
if [ $# -gt 0 ]; then dirs=("${@/%//nixos}"); else
  dirs=()
  for d in */nixos; do [ -e "$d/.retired" ] || dirs+=("$d"); done # retired: see README
fi
for d in "${dirs[@]}"; do
  (cd "$d" && nix flake update site 2>&1 | grep -E "Updated input|error" || true)
done
git status --short -- '*/nixos/flake.lock'
