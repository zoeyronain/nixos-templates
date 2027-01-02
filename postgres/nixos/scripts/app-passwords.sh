#!/usr/bin/env bash
# New passwords for the apps' accounts, each encrypted for both machines (you run it):
#   secrets/fluxer.password, secrets/pluralkit.password      for this server
#   ../../fluxer/nixos/secrets/postgres-home.env             the same ones, as the addresses
#                                                            Fluxer and PluralKit connect with
#
#   postgres/nixos/scripts/app-passwords.sh
#
# Needs the admin age key in ~/.config/sops/age/keys.txt and site-vars.sh of nixos-site
# (SITE_VARS). Shows nothing secret and refuses to replace existing files.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v sops >/dev/null; then
  exec nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#sops -c ./scripts/app-passwords.sh
fi
# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
host=${IP_POSTGRES:?IP_POSTGRES is not in site-vars.sh: pull nixos-site first}

there=../../fluxer/nixos
for f in secrets/fluxer.password secrets/pluralkit.password "$there/secrets/postgres-home.env"; do
  [ ! -e "$f" ] || { echo "$f exists, nothing done" >&2; exit 1; }
done

umask 077
tmp=$(mktemp -d -p /dev/shm)
trap 'find "$tmp" -type f -exec shred -fu {} + 2>/dev/null; rm -rf "$tmp"' EXIT
for n in fluxer pluralkit; do
  head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' >"$tmp/$n"
  sops encrypt --input-type binary --output-type json --filename-override "secrets/$n.password" "$tmp/$n" >"$tmp/$n.enc"
  grep -q 'ENC\[' "$tmp/$n.enc"
done
fluxer=$(cat "$tmp/fluxer") pluralkit=$(cat "$tmp/pluralkit")
printf '%s\n' \
  "FLUXER_POSTGRES_URL=postgres://fluxer:$fluxer@$host:5432/fluxer" \
  "PLURALKIT_URI=postgresql://pluralkit:$pluralkit@$host:5432/pluralkit" \
  "PLURALKIT_DOTNET=Host=$host;Username=pluralkit;Password=$pluralkit;Database=pluralkit;SSL Mode=Require;Trust Server Certificate=true" \
  >"$tmp/env"
(cd "$there" && sops encrypt --input-type dotenv --output-type dotenv \
  --filename-override secrets/postgres-home.env "$tmp/env") >"$tmp/env.enc"
[ "$(grep -c '=ENC\[' "$tmp/env.enc")" -ge 3 ]

# Everything is encrypted: only now are files written.
for n in fluxer pluralkit; do install -m 644 "$tmp/$n.enc" "secrets/$n.password"; done
install -m 644 "$tmp/env.enc" "$there/secrets/postgres-home.env"
echo "done: two files in postgres/nixos/secrets, one in fluxer/nixos/secrets"
