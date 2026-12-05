#!/usr/bin/env bash
# Move Plex (CT 123, Ubuntu) and Jellyfin (CT 129, Ubuntu; its *arr apps stay)
# into the NixOS CT 809.
#
#   ./scripts/migrate-media.sh [NEW_HOST]     # default <media-ip>
#
# Old: plexmediaserver (CT 123) and jellyfin (CT 129) stopped and disabled.
# New: fresh first-boot state removed, then
#   Plex      .../Application Support/Plex Media Server -> /var/lib/plex/Plex Media Server
#             (without Codecs, Drivers, Updates, Crash Reports: Plex fetches/recreates them)
#   Jellyfin  /var/lib/jellyfin  -> /var/lib/jellyfin
#             /etc/jellyfin      -> /var/lib/jellyfin/config
#             /var/cache/jellyfin -> /var/cache/jellyfin
#             encoding.xml: the Ubuntu ffmpeg path is dropped (NixOS passes --ffmpeg)
# Data is streamed old -> this workstation -> new; secrets (Plex token etc.) are
# never printed. Rollback: `systemctl enable --now` the services on the old CTs.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
NEW="${1:-${IP_MEDIA}}"
PVE=root@${IP_PVE}
PLEX_OLD="/var/lib/plexmediaserver/Library/Application Support"

old() { local ct=$1; shift; ssh "$PVE" "pct exec $ct -- $*"; }
new() { ssh "zastra@$NEW" "$@"; }

echo "== old: stop + disable Plex (CT 123) and Jellyfin (CT 129)"
old 123 systemctl disable --now plexmediaserver
old 129 systemctl disable --now jellyfin

echo "== new: stop services, clear first-boot state"
new "sudo systemctl stop plex jellyfin && sudo find /var/lib/plex /var/lib/jellyfin /var/cache/jellyfin -mindepth 1 -delete"

echo "== Plex data"
old 123 tar -C "'$PLEX_OLD'" --exclude="'Plex Media Server/Codecs'" --exclude="'Plex Media Server/Drivers'" \
  --exclude="'Plex Media Server/Updates'" --exclude="'Plex Media Server/Crash Reports'" \
  --exclude="'Plex Media Server/plexmediaserver.pid'" -cf - "'Plex Media Server'" \
  | new "sudo tar -C /var/lib/plex --no-same-owner -xf - && sudo chown -R plex:plex /var/lib/plex"

echo "== Jellyfin data, config, cache"
old 129 tar -C /var/lib/jellyfin -cf - . | new "sudo tar -C /var/lib/jellyfin --no-same-owner -xf -"
old 129 tar -C /etc/jellyfin -cf - . | new "sudo install -d /var/lib/jellyfin/config && sudo tar -C /var/lib/jellyfin/config --no-same-owner -xf -"
old 129 tar -C /var/cache/jellyfin -cf - . | new "sudo tar -C /var/cache/jellyfin --no-same-owner -xf -"
new "sudo sed -i -E '/<EncoderAppPath(Display)?>/d' /var/lib/jellyfin/config/encoding.xml && sudo chown -R jellyfin:jellyfin /var/lib/jellyfin /var/cache/jellyfin"

echo "== new: start"
new 'sudo systemctl start plex jellyfin; for i in $(seq 1 60); do p=$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:32400/identity); j=$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:8096/System/Info/Public); [ "$p" = 200 ] && [ "$j" = 200 ] && break; sleep 3; done; echo "plex /identity: $p   jellyfin /System/Info/Public: $j"'
