#!/usr/bin/env bash
# Everything this container needs before its first installation, in one go (you run it):
#   .sops.yaml                          with a new age key for the host, kept in Vaultwarden
#   secrets/nix-access-tokens           the GitHub token Forgejo's host uses for `site`
#   secrets/authentik-agent-enroll.env  the enrollment token Forgejo's host uses
#
#   postgres/nixos/scripts/secrets.sh
#
# Needs the nixos Vaultwarden account unlocked (`bwunlock_nixos` in fish) and the admin age
# key in ~/.config/sops/age/keys.txt. Nothing secret is printed.
set -euo pipefail
cd "$(dirname "$0")/../../.."

if ! command -v sops >/dev/null; then
  exec nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#sops \
    -c ./postgres/nixos/scripts/secrets.sh
fi

session="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bw-session-nixos"
if [ -z "${NIXOS_BW_SESSION:-}" ] && [ -r "$session" ]; then
  NIXOS_BW_SESSION=$(cat "$session")
fi
export NIXOS_BW_SESSION="${NIXOS_BW_SESSION:-}"

scripts/age-keys.sh postgres
scripts/authentik-enroll-secrets.sh --from forgejo postgres

umask 077
tmp=$(mktemp -d -p /dev/shm)
trap 'find "$tmp" -type f -exec shred -fu {} + 2>/dev/null; rm -rf "$tmp"' EXIT
(cd forgejo/nixos && sops decrypt --input-type binary --output-type binary secrets/nix-access-tokens) >"$tmp/plain"
grep -q '^access-tokens = .\+' "$tmp/plain" || { echo "no token in forgejo's file" >&2; exit 1; }
(cd postgres/nixos && sops encrypt --input-type binary --output-type json \
  --filename-override secrets/nix-access-tokens "$tmp/plain") >"$tmp/enc"
grep -q 'ENC\[' "$tmp/enc" || { echo "encryption failed; nothing was saved" >&2; exit 1; }
install -m 644 "$tmp/enc" postgres/nixos/secrets/nix-access-tokens
echo "done: postgres/nixos/.sops.yaml and two files in postgres/nixos/secrets"
