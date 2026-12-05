#!/usr/bin/env bash
# Move Sonarr, Radarr, Lidarr, Prowlarr, Bazarr and Unpackerr from CT 129 (Ubuntu)
# to the NixOS media CT 809.
#
#   ./scripts/migrate-arr.sh [NEW_HOST]     # default <media-ip>
#
# Old (CT 129): the services are stopped and disabled; their data is left untouched, so
#   rollback = `systemctl enable --now <app>` there (the DBs on 809 get migrated forward
#   to the newer nixpkgs versions on first start, which CT 129's versions can't read).
# New (CT 809): first-boot state removed, then
#   /var/lib/{sonarr,radarr,lidarr}  -> same paths              (owner <app>:media-files)
#   /var/lib/prowlarr                -> /var/lib/private/prowlarr (DynamicUser; systemd chowns)
#   /opt/bazarr/data                 -> /var/lib/bazarr          (owner bazarr:media-files)
#   /etc/unpackerr/unpackerr.conf    -> /var/lib/secrets/unpackerr.conf (root 0600)
#   logs/ and *.pid are not copied.
# Data is streamed old -> this workstation -> new; config files with API keys are never printed.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
NEW="${1:-${IP_MEDIA}}"
PVE=root@${IP_PVE}
OLD_CT=129
APPS="sonarr radarr lidarr prowlarr bazarr unpackerr"

old() { ssh "$PVE" "pct exec $OLD_CT -- $*"; }
new() { ssh "zastra@$NEW" "$@"; }
copy() { # copy <old dir> <new dir>
  old tar -C "$1" --exclude=./logs --exclude=./log --exclude='./*.pid' -cf - . \
    | new "sudo install -d -m 0750 '$2' && sudo tar -C '$2' --no-same-owner -xf -"
}

echo "== old: stop + disable ($APPS)"
old systemctl disable --now $APPS

echo "== new: stop, clear first-boot state"
new "sudo systemctl stop $APPS 2>/dev/null; sudo rm -rf /var/lib/sonarr /var/lib/radarr /var/lib/lidarr /var/lib/private/prowlarr /var/lib/bazarr"

for a in sonarr radarr lidarr; do
  echo "== $a"; copy /var/lib/$a /var/lib/$a
  new "sudo chown -R $a:media-files /var/lib/$a"
done
echo "== prowlarr"; copy /var/lib/prowlarr /var/lib/private/prowlarr
new "sudo chmod 0700 /var/lib/private"
echo "== bazarr"; copy /opt/bazarr/data /var/lib/bazarr
new "sudo chown -R bazarr:media-files /var/lib/bazarr"

echo "== unpackerr config"
old cat /etc/unpackerr/unpackerr.conf \
  | new "sudo install -d -m 0700 /var/lib/secrets && sudo sh -c 'umask 077; cat > /var/lib/secrets/unpackerr.conf' && echo \"  bytes: \$(sudo stat -c %s /var/lib/secrets/unpackerr.conf)\""

echo "== new: start"
new "sudo systemctl start $APPS"
new 'for a in sonarr:8989 radarr:7878 lidarr:8686 prowlarr:9696 bazarr:6767; do n=${a%%:*}; p=${a##*:}; for i in $(seq 1 60); do c=$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:$p/ping); [ "$c" = 200 ] && break; sleep 3; done; echo "  $n /ping: $c ($(systemctl is-active $n))"; done; echo "  unpackerr: $(systemctl is-active unpackerr)"'
