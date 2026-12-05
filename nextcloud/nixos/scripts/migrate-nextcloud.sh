#!/usr/bin/env bash
# Single-pass migration of Nextcloud from the Ubuntu VM to the NixOS CT.
# Nextcloud on the old VM is in maintenance mode for the whole copy.
#
#   ./scripts/migrate-nextcloud.sh [OLD_HOST] [NEW_HOST]   # default <nextcloud-old-ip> <nextcloud-ip>
#
# Needs: ssh as zastra with passwordless sudo on both hosts. Data is streamed
# old -> this workstation -> new as a tar pipe; nothing is written to disk here
# and no secrets are printed.
#
# What it does:
#   old: maintenance mode on, cron timer stopped, mysqldump of `nextcloud`
#   new: data dir + config.php + dump streamed in, imported into MariaDB 11.8,
#        root storage id moved to the new data path, memcache.kvstore and
#        files_antivirus dropped, maintenance off, nextcloud-setup (occ upgrade +
#        enable nixpkgs apps), richdocuments pointed at office.<lab-domain>.
# The old VM stays in maintenance mode afterwards (rollback: maintenance:mode --off).
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"

OLD="${1:-${IP_NEXTCLOUD_OLD}}"
NEW="${2:-${IP_NEXTCLOUD}}"
OLD_DATA=/var/www/nextcloud-data
OLD_WEB=/var/www/nextcloud
NEW_HOME=/var/lib/nextcloud

echo "== old: maintenance on, cron off"
ssh "zastra@$OLD" "cd $OLD_WEB && sudo -u www-data php occ maintenance:mode --on && sudo systemctl stop nextcloudcron.timer nextcloudcron.service"

echo "== new: stop Nextcloud services, clear the throwaway install"
ssh "zastra@$NEW" "sudo systemctl stop phpfpm-nextcloud.service nextcloud-cron.timer nextcloud-setup.service; sudo find $NEW_HOME/data -mindepth 1 -delete; sudo install -d -m 0750 -o nextcloud -g nextcloud $NEW_HOME/data $NEW_HOME/config"

echo "== copy data dir (old -> new, streamed)"
ssh "zastra@$OLD" "sudo tar -C $OLD_DATA -cf - ." \
  | ssh "zastra@$NEW" "sudo tar -C $NEW_HOME/data --no-same-owner -xf -"

echo "== copy config.php and database dump (streamed)"
ssh "zastra@$OLD" "sudo cat $OLD_WEB/config/config.php" \
  | ssh "zastra@$NEW" "sudo install -m 0640 -o nextcloud -g nextcloud /dev/stdin $NEW_HOME/config/config.php"
ssh "zastra@$OLD" "sudo mysqldump --single-transaction --quick --routines --default-character-set=utf8mb4 nextcloud" \
  | ssh "zastra@$NEW" "sudo bash -c 'mysql -e \"DROP DATABASE IF EXISTS nextcloud; CREATE DATABASE nextcloud CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;\" && mysql nextcloud'"

echo "== new: fix ownership, storage id, config; run nextcloud-setup"
ssh "zastra@$NEW" sudo bash -euo pipefail -s -- "$OLD_DATA" "$NEW_HOME" <<'NEWSIDE'
OLD_DATA=$1 NEW_HOME=$2
export PATH=/run/current-system/sw/bin:$PATH
OCC=nextcloud-occ

chown -R nextcloud:nextcloud "$NEW_HOME/data" "$NEW_HOME/config"
mysql -e "GRANT ALL PRIVILEGES ON nextcloud.* TO 'nextcloud'@'localhost';"
# The root ("local::") storage id carries the data path; move it, or Nextcloud
# would create a fresh storage and orphan appdata/previews.
mysql nextcloud -e "UPDATE oc_storages SET id='local::$NEW_HOME/data/' WHERE id='local::$OLD_DATA/';"

$OCC config:system:delete memcache.kvstore || true   # old valkey socket; Redis now comes from NixOS
$OCC config:system:delete apps_paths || true         # set by NixOS
$OCC config:app:set files_antivirus enabled --value=no || true
$OCC maintenance:mode --off

systemctl restart nextcloud-setup.service
systemctl start phpfpm-nextcloud.service nextcloud-cron.timer

$OCC config:app:set richdocuments wopi_url --value=https://office.${DOMAIN_LAB}
$OCC config:app:set richdocuments public_wopi_url --value=https://office.${DOMAIN_LAB}
$OCC config:app:set richdocuments wopi_allowlist --value=${IP_NEXTCLOUD},${IP_EDGE},127.0.0.1

$OCC status --output=json
echo
echo "users: $($OCC user:list --output=json | jq length)"
echo "data: $(du -sh "$NEW_HOME/data" | cut -f1)"
NEWSIDE
