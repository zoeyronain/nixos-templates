#!/usr/bin/env bash
# Ad blocking for Technitium (CT 808), carried over from the Pi-hole on CT 116.
# Technitium keeps this in its own config, not in Nix, so this script is the
# record of it. Safe to re-run: settings are set, zone entries are added again.
#
#   ssh zastra@<technitium-ip> 'sudo bash -s' < scripts/configure-blocking.sh
#
# Runs on the CT as root; logs in to the local API with the admin password file
# (never printed).
set -euo pipefail
API=http://127.0.0.1:5380/api

# Pi-hole CT 116's enabled adlists (same URLs; Technitium reads hosts and
# Adblock Plus formats).
BLOCK_LISTS=(
  "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
  "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/pro.txt"
  "https://raw.githubusercontent.com/r0xd4n3t/pihole-adblock-lists/refs/heads/main/pihole_adlists.txt"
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

PW=$(cat /var/lib/secrets/technitium-admin-password)
TOKEN=$(curl -s --data-urlencode user=admin --data-urlencode "pass=$PW" "$API/user/login" | jq -r '.token // empty')
[ -n "$TOKEN" ] || { echo "login failed" >&2; exit 1; }
trap 'curl -s "$API/user/logout?token=$TOKEN" >/dev/null' EXIT

ok() { jq -r .status; }

URLS=$(IFS=,; echo "${BLOCK_LISTS[*]}")
echo "settings: $(curl -s "$API/settings/set" \
  --data-urlencode "token=$TOKEN" \
  --data-urlencode "enableBlocking=true" \
  --data-urlencode "blockingType=AnyAddress" \
  --data-urlencode "allowTxtBlockingReport=true" \
  --data-urlencode "blockListUrls=$URLS" \
  --data-urlencode "blockListUrlUpdateIntervalHours=24" | ok)"

for d in "${ALLOW[@]}"; do printf 'allow %-34s %s\n' "$d" "$(curl -s "$API/allowed/add" --data-urlencode "token=$TOKEN" --data-urlencode "domain=$d" | ok)"; done
for d in "${BLOCK[@]}"; do printf 'block %-34s %s\n' "$d" "$(curl -s "$API/blocked/add" --data-urlencode "token=$TOKEN" --data-urlencode "domain=$d" | ok)"; done

echo "force list download: $(curl -s "$API/settings/forceUpdateBlockLists" --data-urlencode "token=$TOKEN" | ok)"
