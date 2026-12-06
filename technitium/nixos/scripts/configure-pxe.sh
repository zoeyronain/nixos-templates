#!/usr/bin/env bash
# Network boot (PXE) fields of Technitium's DHCP scope `Default`: UEFI clients get
# netboot.xyz from this host's TFTP server (../modules/tftp.nix). Technitium keeps
# the scope in its own config, not in Nix, so this script is the record of these two
# fields. Everything else in the scope (range, lease time, DNS, reservations) is
# managed in the web console and left alone: the API's scopes/set changes only the
# fields it is given. It never enables or disables the scope. Safe to re-run.
#
#   ssh zastra@<technitium-ip> 'sudo bash -s' < scripts/configure-pxe.sh
#
# Runs on the CT as root; logs in to the local API with the admin password file
# (never printed).
set -euo pipefail
API=http://127.0.0.1:5380/api
SCOPE=Default

# netboot.xyz build that uses the firmware's own NIC driver. For BIOS clients use
# netboot.xyz.kpxe instead (one boot file per scope).
BOOT_FILE=netboot.xyz-snp.efi

PW=$(cat /var/lib/secrets/technitium-admin-password)
TOKEN=$(curl -s --data-urlencode user=admin --data-urlencode "pass=$PW" "$API/user/login" | jq -r '.token // empty')
[ -n "$TOKEN" ] || { echo "login failed" >&2; exit 1; }
trap 'curl -s "$API/user/logout?token=$TOKEN" >/dev/null' EXIT

# serverAddress empty = "next server" is the DHCP server's own address (this host).
status=$(curl -s "$API/dhcp/scopes/set" \
  --data-urlencode "token=$TOKEN" \
  --data-urlencode "name=$SCOPE" \
  --data-urlencode "bootFileName=$BOOT_FILE" \
  --data-urlencode "serverAddress=" | jq -r '.status + " " + (.errorMessage // "")')
echo "set $SCOPE: $status"
[ "${status%% *}" = ok ] || exit 1

curl -s "$API/dhcp/scopes/get" --data-urlencode "token=$TOKEN" --data-urlencode "name=$SCOPE" \
  | jq '.response | {bootFileName, serverAddress: (.serverAddress // "(this host)")}'
curl -s "$API/dhcp/scopes/list" --data-urlencode "token=$TOKEN" \
  | jq --arg s "$SCOPE" '.response.scopes[] | select(.name == $s) | {enabled}'
