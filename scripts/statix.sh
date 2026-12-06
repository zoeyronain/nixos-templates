#!/usr/bin/env bash
# Lint every tracked .nix file with statix (settings: statix.toml at the repo root).
# Run by the pre-commit hook and the lint workflow. Uses statix from PATH if it is
# installed, otherwise runs it from nixpkgs.
#   scripts/statix.sh          check, exit 1 on any finding
#   scripts/statix.sh fix      apply statix's own fixes in place
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
mode="${1:-check}"
case "$mode" in
  check | fix) ;;
  *) echo "usage: $0 [check|fix]" >&2; exit 2 ;;
esac
if command -v statix >/dev/null; then
  statix "$mode" .
else
  nix run nixpkgs#statix -- "$mode" .
fi
