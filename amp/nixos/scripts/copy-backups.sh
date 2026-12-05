#!/usr/bin/env bash
# Copy the newest AMP backup of each instance from the live Debian VM 145 to the
# NixOS VM 812, without touching the running servers.
#
#   ./scripts/copy-backups.sh [NEW_HOST] [RATE]   # default <amp-ip>, 60m (pv -L)
#
# Old (amp@<amp-old-ip>, read-only): /home/amp/.ampdata/instances/<I>/Backups/
#   newest *.zip + Backups.json, read at idle IO priority, rate-limited by pv.
# New: /home/amp/migration/<I>/ (amp:amp). Each zip is verified with the SHA-256 of
#   the stream as it left the old VM. Restoring is a separate, manual AMP step.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
NEW="${1:-${IP_AMP}}"
RATE="${2:-60m}"
OLD=amp@${IP_AMP_OLD}
INSTANCES="Velocity01 FTB01 Vanilla01 Hardcore01"

for I in $INSTANCES; do
  SRC="/home/amp/.ampdata/instances/$I/Backups"
  ZIP=$(ssh "$OLD" "ls -1t $SRC/*.zip | head -1")
  NAME=$(basename "$ZIP")
  SIZE=$(ssh "$OLD" "stat -c %s '$ZIP'")
  DST="/home/amp/migration/$I"
  echo "== $I: $NAME ($((SIZE / 1024 / 1024)) MiB)"
  ssh "zastra@$NEW" "sudo install -d -o amp -g amp -m 0750 /home/amp/migration '$DST'"
  ssh "$OLD" "cat '$SRC/Backups.json'" \
    | ssh "zastra@$NEW" "sudo -u amp tee '$DST/Backups.json' >/dev/null"
  SUM=$(ssh "$OLD" "ionice -c3 nice -n19 cat '$ZIP'" \
    | pv -q -L "$RATE" \
    | tee >(ssh "zastra@$NEW" "sudo -u amp tee '$DST/$NAME.part' >/dev/null") \
    | sha256sum | cut -d' ' -f1)
  sleep 2
  GOT=$(ssh "zastra@$NEW" "sudo -u amp sha256sum '$DST/$NAME.part' | cut -d' ' -f1; sudo -u amp stat -c %s '$DST/$NAME.part'")
  if [ "$(echo "$GOT" | head -1)" = "$SUM" ] && [ "$(echo "$GOT" | tail -1)" = "$SIZE" ]; then
    ssh "zastra@$NEW" "sudo -u amp mv '$DST/$NAME.part' '$DST/$NAME'"
    echo "   ok  sha256 $SUM"
  else
    echo "   MISMATCH: stream $SUM, received $(echo "$GOT" | tr '\n' ' ')" >&2
    exit 1
  fi
done
ssh "zastra@$NEW" "sudo -u amp bash -c 'du -sh /home/amp/migration/*'"
