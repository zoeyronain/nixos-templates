#!/usr/bin/env bash
# Write secrets/backup.env (sops) for modules/backup.nix: asks for the Backblaze B2 key
# (hidden), checks that it opens the bucket, and generates the restic password once.
# Running it again replaces the B2 key and keeps the password.
#
#   forgejo/nixos/scripts/backup-secret.sh
#
# In Backblaze first: a private bucket named NAME_FORGEJOBACKUPBUCKET (site-vars.sh), and
# an application key for only that bucket, Read and Write.
# Needs the admin age key in ~/.config/sops/age/keys.txt. Nothing secret is printed.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v sops >/dev/null || ! command -v restic >/dev/null || ! command -v openssl >/dev/null; then
  exec nix --extra-experimental-features 'nix-command flakes' shell \
    nixpkgs#sops nixpkgs#restic nixpkgs#openssl -c "./scripts/$(basename "$0")" "$@"
fi

# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
: "${NAME_FORGEJOBACKUPBUCKET:?not in site-vars.sh}"
out=secrets/backup.env

tmp=$(mktemp -d)
chmod 700 "$tmp"
trap 'find "$tmp" -type f -exec shred -u {} + 2>/dev/null; rm -rf "$tmp"' EXIT

if [ -s "$out" ]; then
  sops decrypt --input-type binary --output-type binary "$out" >"$tmp/old"
  RESTIC_PASSWORD=$(sed -n 's/^RESTIC_PASSWORD=//p' "$tmp/old")
  [ -n "$RESTIC_PASSWORD" ] || { echo "no RESTIC_PASSWORD in $out" >&2; exit 1; }
  echo "keeping the existing restic password"
else
  RESTIC_PASSWORD=$(openssl rand -hex 32)
fi

echo "bucket: $NAME_FORGEJOBACKUPBUCKET"
read -rp "keyID: " AWS_ACCESS_KEY_ID
read -rsp "applicationKey (hidden): " AWS_SECRET_ACCESS_KEY
echo
[ -n "$AWS_ACCESS_KEY_ID" ] && [ -n "$AWS_SECRET_ACCESS_KEY" ] || { echo "empty key" >&2; exit 1; }
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY RESTIC_PASSWORD

# 0: the repository exists; 10: the key works and there is no repository yet.
# restic keeps retrying a refused key, hence the time limit.
echo "checking the key (up to a minute)"
status=0
timeout 60 restic -r "s3:https://s3.us-east-005.backblazeb2.com/$NAME_FORGEJOBACKUPBUCKET/forgejo" \
  --no-cache cat config --no-lock >/dev/null 2>"$tmp/err" || status=$?
if [ "$status" -ne 0 ] && [ "$status" -ne 10 ]; then
  echo "Backblaze refused it; nothing was written:" >&2
  tail -3 "$tmp/err" | cut -c1-300 >&2
  exit 1
fi

mkdir -p secrets
printf '%s=%s\n' AWS_ACCESS_KEY_ID "$AWS_ACCESS_KEY_ID" \
  AWS_SECRET_ACCESS_KEY "$AWS_SECRET_ACCESS_KEY" \
  RESTIC_PASSWORD "$RESTIC_PASSWORD" >"$tmp/plain"
sops encrypt --input-type binary --output-type json --filename-override "$out" "$tmp/plain" >"$tmp/enc"
mv "$tmp/enc" "$out"
echo "key works; wrote forgejo/nixos/$out"
