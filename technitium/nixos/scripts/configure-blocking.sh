#!/usr/bin/env bash
# Ad blocking for Technitium (CT 808), carried over from the Pi-hole on CT 116.
# Technitium keeps this in its own config, not in Nix, so this script is the
# record of it. Safe to re-run: settings are set, zone entries are added again.
#
#   ssh zastra@<technitium-ip> 'sudo bash -s' < scripts/configure-blocking.sh
#
# Runs on the CT as root; logs in to the local API with the admin password file.
set -euo pipefail

# The Pi-hole's adlists (same URLs; Technitium reads hosts and Adblock Plus
# formats). r0xd4n3t's list was dropped 2026-12-24: it blocked valid sites
# (ipchicken.com, icanhazip.com, api.ipify.org, ...).
BLOCK_LISTS=(
  "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
  "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/pro.txt"
  "https://big.oisd.nl"
)

# Pi-hole allowlist (exact + the mangadex regex). Technitium's Allowed zone also
# covers subdomains.
ALLOW=(
  clienttracing-pa.googleapis.com
  events.bsky.app
  log.lovense-api.com
  notify.bugsnag.com
  o345061.ingest.sentry.io
  s.nitropay.com
  sdk.iad-05.braze.com
  thirdparty.bnc.lt
  vanced.to
  mangadex.org
)

# Pi-hole deny regexes "(\.|^)X$" = X and its subdomains = a Blocked zone entry.
# "(ads|logs|cloudservices).roku.com$" becomes three entries.
BLOCK=(
  msecnd.net
  ospserver.net
  samsung-updates.com
  samsungadhub.com
  samsungads.com
  samsungcloudcdn.com
  samsungotn.net
  ads.roku.com
  logs.roku.com
  cloudservices.roku.com
)

# --- Technitium API helpers (same in configure-pxe.sh) ------------------------------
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

URLS=$(IFS=,; echo "${BLOCK_LISTS[*]}")
api settings/set \
  --data-urlencode "enableBlocking=true" \
  --data-urlencode "blockingType=NxDomain" \
  --data-urlencode "allowTxtBlockingReport=true" \
  --data-urlencode "blockListUrls=$URLS" \
  --data-urlencode "blockListUrlUpdateIntervalHours=24" >/dev/null
echo "settings: ok"

# One failed entry doesn't stop the rest; the script still fails at the end.
failed=0
for d in "${ALLOW[@]}"; do
  if api allowed/add --data-urlencode "domain=$d" >/dev/null; then st=ok; else st=failed; failed=1; fi
  printf 'allow %-34s %s\n' "$d" "$st"
done
for d in "${BLOCK[@]}"; do
  if api blocked/add --data-urlencode "domain=$d" >/dev/null; then st=ok; else st=failed; failed=1; fi
  printf 'block %-34s %s\n' "$d" "$st"
done

api settings/forceUpdateBlockLists >/dev/null
echo "force list download: ok"
exit "$failed"
