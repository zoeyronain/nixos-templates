#!/usr/bin/env bash
# Keys for the live copy on the standby server (../modules/standby.nix), you run it once:
#   secrets/standby-link.key         this machine's private key of the WireGuard link
#   secrets/standby-copy.password    password of the account the copy logs in with
#   talos-nixidy: secrets/standby/postgres-home-login.sops.yaml   the same password there
#
#   postgres/nixos/scripts/standby-link.sh
#
# Needs the admin age key in ~/.config/sops/age/keys.txt and a checkout of talos-nixidy
# (NIXIDY, default ~/projects/talos-nixidy). Prints only the public key.
# Refuses to replace existing files.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v sops >/dev/null || ! command -v wg >/dev/null || ! command -v yq >/dev/null; then
  exec nix --extra-experimental-features 'nix-command flakes' shell \
    nixpkgs#sops nixpkgs#wireguard-tools nixpkgs#yq-go -c ./scripts/standby-link.sh
fi

there=${NIXIDY:-$HOME/projects/talos-nixidy}
login=secrets/standby/postgres-home-login.sops.yaml
[ -f "$there/secrets/standby/ksops.yaml" ] || { echo "no talos-nixidy in $there" >&2; exit 1; }
for f in secrets/standby-link.key secrets/standby-copy.password "$there/$login"; do
  [ ! -e "$f" ] || { echo "$f exists, nothing done" >&2; exit 1; }
done

umask 077
tmp=$(mktemp -d -p /dev/shm)
trap 'find "$tmp" -type f -exec shred -fu {} + 2>/dev/null; rm -rf "$tmp"' EXIT

wg genkey >"$tmp/key"
head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' >"$tmp/password"
printf '%s\n' "apiVersion: v1" "kind: Secret" "metadata:" \
  "    name: postgres-home-login" "    namespace: postgres-home" \
  "type: kubernetes.io/basic-auth" "stringData:" "    username: standby" \
  "    password: $(cat "$tmp/password")" >"$tmp/login"

encrypt() { # plain file, name under secrets/
  sops encrypt --input-type binary --output-type json --filename-override "secrets/$2" "$1" >"$1.enc"
  grep -q 'ENC\[' "$1.enc"
}
encrypt "$tmp/key" standby-link.key
encrypt "$tmp/password" standby-copy.password
(cd "$there" && sops encrypt --input-type yaml --output-type yaml --filename-override "$login" "$tmp/login") >"$tmp/login.enc"
grep -q 'ENC\[' "$tmp/login.enc"

# Everything is encrypted: only now are files written.
install -m 644 "$tmp/key.enc" secrets/standby-link.key
install -m 644 "$tmp/password.enc" secrets/standby-copy.password
install -m 644 "$tmp/login.enc" "$there/$login"
yq -i '.files = (.files + ["postgres-home-login.sops.yaml"] | unique)' "$there/secrets/standby/ksops.yaml"
echo "done; public key of the link: $(wg pubkey <"$tmp/key")"
