#!/usr/bin/env bash
# Write <template>/nixos/secrets/backup.env (sops) for that machine's restic backup: asks for
# the Backblaze B2 key (hidden), checks that it can read and write the bucket, creates the
# restic repository in it and generates the restic password once. Running it again replaces
# the B2 key and keeps the password.
#
#   scripts/backup-secret.sh authentik | bookstack | desktop | fluxer | forgejo | vaultwarden
#
# fluxer: the HOURLY backup, in secrets/hourly-backup.env. Its secrets/backup.env belongs to the nightly one and is not touched.
#
# In Backblaze first: a private bucket with the name in site-vars.sh (NAME_<TEMPLATE>BACKUPBUCKET),
# lifecycle "Keep only the last version", and an application key for only that bucket,
# Read and Write.
# Needs the admin age key in ~/.config/sops/age/keys.txt. Nothing secret is printed.
# BUCKET: a bucket that is not in site-vars.sh yet. For tests: REPO (another restic repository) and OUT (another file under secrets/).
set -euo pipefail
cd "$(dirname "$0")/.."
name=${1:-}
case $name in
  authentik | bookstack | desktop | fluxer | forgejo | vaultwarden) ;;
  *) sed -n "2,17p" "scripts/$(basename "$0")" | sed "s/^# \\{0,1\\}//"; exit 1 ;;
esac

if ! command -v sops >/dev/null || ! command -v restic >/dev/null || ! command -v openssl >/dev/null; then
  exec nix --extra-experimental-features 'nix-command flakes' shell \
    nixpkgs#sops nixpkgs#restic nixpkgs#openssl -c "./scripts/$(basename "$0")" "$@"
fi

# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
var=NAME_${name^^}BACKUPBUCKET file=backup.env
[ "$name" != fluxer ] || var=NAME_FLUXERHOURLYBACKUPBUCKET file=hourly-backup.env
bucket=${BUCKET:-${!var:-}}
[ -n "$bucket" ] || { echo "$var is not in site-vars.sh: pull nixos-site first" >&2; exit 1; }
cd "$name/nixos"
repo=${REPO:-s3:https://s3.us-east-005.backblazeb2.com/$bucket/$name}
out=${OUT:-secrets/$file}

umask 077
tmp=$(mktemp -d -p /dev/shm)
trap 'find "$tmp" -type f -exec shred -fu {} + 2>/dev/null; rm -rf "$tmp"' EXIT

if [ -s "$out" ]; then
  sops decrypt --input-type binary --output-type binary "$out" >"$tmp/old"
  RESTIC_PASSWORD=$(sed -n 's/^RESTIC_PASSWORD=//p' "$tmp/old")
  [ -n "$RESTIC_PASSWORD" ] || { echo "no RESTIC_PASSWORD in $out" >&2; exit 1; }
  echo "keeping the existing restic password"
else
  RESTIC_PASSWORD=$(openssl rand -hex 32)
fi

echo "bucket: $bucket"
read -rp "keyID: " AWS_ACCESS_KEY_ID
read -rsp "applicationKey (hidden): " AWS_SECRET_ACCESS_KEY
echo
[ -n "$AWS_ACCESS_KEY_ID" ] && [ -n "$AWS_SECRET_ACCESS_KEY" ] || { echo "empty key" >&2; exit 1; }
export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY RESTIC_PASSWORD

# restic keeps retrying a refused key, hence the time limit.
try() { timeout 60 restic -r "$repo" --no-cache "$@" >/dev/null 2>"$tmp/err"; }
refused() {
  echo "$1; nothing was saved:" >&2
  tail -3 "$tmp/err" | cut -c1-300 >&2
  exit 1
}

# Encrypted before anything is created, so the password of a new repository is never lost.
printf '%s=%s\n' AWS_ACCESS_KEY_ID "$AWS_ACCESS_KEY_ID" \
  AWS_SECRET_ACCESS_KEY "$AWS_SECRET_ACCESS_KEY" \
  RESTIC_PASSWORD "$RESTIC_PASSWORD" >"$tmp/plain"
sops encrypt --input-type binary --output-type json --filename-override "$out" "$tmp/plain" >"$tmp/enc"
grep -q 'ENC\[' "$tmp/enc" || { echo "encryption failed; nothing was saved" >&2; exit 1; }

# 0: the repository exists; 10: the key works and there is no repository yet.
echo "checking the key (up to two minutes)"
status=0
try cat config --no-lock || status=$?
case $status in
  # A check takes and removes a lock, so the key can write and delete too.
  0) try check || refused "the key cannot write to the bucket, or the repository is damaged" ;;
  10) try init || refused "the key can read, but creating the repository failed (Read and Write?)" ;;
  *) refused "the key or the password does not open the bucket" ;;
esac

mkdir -p "$(dirname "$out")"
install -m 644 "$tmp/enc" "$out"
echo "key works; wrote $name/nixos/$out"
