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
# Runs on the CT as root; logs in to the local API with the admin password file.
set -euo pipefail
SCOPE=Default

# netboot.xyz build that uses the firmware's own NIC driver. For BIOS clients use
# netboot.xyz.kpxe instead (one boot file per scope).
BOOT_FILE=netboot.xyz-snp.efi

# --- Technitium API helpers (same in configure-blocking.sh) --------------------------
# The password and the session token never go on curl's command line (other users
# could see it in ps): curl reads them from stdin, fed by bash builtins.
API=${TECHNITIUM_API:-http://127.0.0.1:5380/api}
PW_FILE=/var/lib/secrets/technitium-admin-password

# api <path> [curl args...]: POST to the API with the session token; prints the JSON
# response. Fails with a message on stderr unless the response's status is "ok".
api() {
  local path=$1 resp status
  shift
  resp=$(printf 'data-urlencode = "token=%s"\n' "${TOKEN:-}" | curl -sS -K - "$@" "$API/$path") \
    || { echo "$path: no answer from $API" >&2; return 1; }
  status=$(jq -r '.status // empty' <<<"$resp" 2>/dev/null) || true
  [ "$status" = ok ] || { echo "$path: ${status:-bad response}: $(jq -r '.errorMessage // empty' <<<"$resp" 2>/dev/null || true)" >&2; return 1; }
  printf '%s\n' "$resp"
}

login() {
  local resp
  [ -r "$PW_FILE" ] || { echo "login: can't read $PW_FILE (run as root)" >&2; return 1; }
  resp=$(printf %s "$(<"$PW_FILE")" | curl -sS --data-urlencode user=admin --data-urlencode pass@- "$API/user/login") \
    || { echo "login: no answer from $API (is technitium-dns-server running?)" >&2; return 1; }
  TOKEN=$(jq -r '.token // empty' <<<"$resp" 2>/dev/null) || true
  [ -n "$TOKEN" ] || { echo "login failed: $(jq -r '.errorMessage // empty' <<<"$resp" 2>/dev/null || true)" >&2; return 1; }
  trap 'api user/logout >/dev/null 2>&1 || true' EXIT
}
# -------------------------------------------------------------------------------------

login

# serverAddress empty = "next server" is the DHCP server's own address (this host).
api dhcp/scopes/set \
  --data-urlencode "name=$SCOPE" \
  --data-urlencode "bootFileName=$BOOT_FILE" \
  --data-urlencode "serverAddress=" >/dev/null
echo "set $SCOPE: ok"

# serverHostName (DHCP sname) is shown so a leftover value is visible; this script
# leaves it alone.
api dhcp/scopes/get --data-urlencode "name=$SCOPE" | jq '.response | {
  bootFileName,
  serverAddress: (.serverAddress // "(this host)"),
  serverHostName: (.serverHostName // "(none)")
}'
api dhcp/scopes/list | jq --arg s "$SCOPE" '.response.scopes[] | select(.name == $s) | {enabled}'
