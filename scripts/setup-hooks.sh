#!/usr/bin/env bash
# Turn on the leak guard hooks for this clone (run once after cloning).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
git config core.hooksPath .githooks
chmod +x .githooks/* scripts/*.sh
echo "hooks enabled: pre-commit runs scripts/leak-check.sh, then the Nix checks (nix run .#hooks); pre-push runs scripts/leak-check.sh"
[ -r "${LEAK_DENYLIST_FILE:-$HOME/projects/nixos-site/denylist.txt}" ] ||
  echo "warning: no denylist yet - clone the private nixos-site repo to ~/projects/nixos-site" >&2
