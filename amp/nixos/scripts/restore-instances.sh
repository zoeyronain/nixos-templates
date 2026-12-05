#!/usr/bin/env bash
# Restore the four instances on VM 812 from the backups copied by copy-backups.sh.
# The instances must already exist (created through ADS with the same names/ports).
#
#   ./scripts/restore-instances.sh [NEW_HOST] [INSTANCE...]   # default .97, all four
#
# Per instance, on the new VM only:
#   - stop the AMP instance (the game server is never started here)
#   - rebind its web UI to 127.0.0.1:<port>, as on VM 145
#   - copy VM 145's instance settings, read-only and never printed:
#       *.kvp (MinecraftModule: Java path, heap, flags, server type/version, game
#       port; backup/schedule/webhook/email plugins) and scheduleEvents/Times.json.
#     Not copied: AMPConfig.conf (the instance's own id and licence), datastore.dat.
#   - check the zip against the SHA-1 in AMP's Backups.json, unpack it into a fresh
#     Minecraft/ (the new empty one is kept as Minecraft.created/), and put the zip +
#     Backups.json into Backups/ so AMP lists it.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
NEW="${1:-${IP_AMP}}"; shift || true
INSTANCES="${*:-Velocity01 Vanilla01 Hardcore01 FTB01}"
OLD=amp@${IP_AMP_OLD}
declare -A PORT=([Velocity01]=8081 [Vanilla01]=8082 [Hardcore01]=8083 [FTB01]=8084)
new() { ssh "zastra@$NEW" "$@"; }

for I in $INSTANCES; do
  echo "== $I"
  D=/home/amp/.ampdata/instances/$I
  M=/home/amp/migration/$I
  new "sudo -iu amp ampinstmgr stop $I >/dev/null 2>&1 || true; sudo -iu amp ampinstmgr rebind $I 127.0.0.1 ${PORT[$I]} >/dev/null"

  echo "   settings"
  for f in $(ssh "$OLD" "cd ~/.ampdata/instances/$I && ls -1 *.kvp scheduleEvents.json scheduleTimes.json 2>/dev/null"); do
    ssh "$OLD" "cat ~/.ampdata/instances/$I/$f" | new "sudo -u amp tee '$D/$f' >/dev/null"
  done

  echo "   data"
  new "sudo -u amp bash -s" <<EOF
set -euo pipefail
cd "$M"
Z=\$(ls -1 *.zip | head -1)
want=\$(jq -r '.[].HashSHA1' Backups.json | head -1)
got=\$(sha1sum "\$Z" | cut -d' ' -f1)
[ "\$want" = "\$got" ] || { echo "   SHA-1 mismatch: \$got != \$want" >&2; exit 1; }
echo "   sha1 ok \$got"
[ -d "$D/Minecraft" ] && mv "$D/Minecraft" "$D/Minecraft.created"
mkdir -p "$D/Minecraft"
unzip -q -o "\$Z" -d "$D/Minecraft" -x '__AMPBackupManifest.ampjson'
mkdir -p "$D/Backups"
cp -n Backups.json "$D/Backups/Backups.json"
ln -f "\$Z" "$D/Backups/\$Z"
echo "   restored \$(du -sh "$D/Minecraft" | cut -f1) into Minecraft/"
EOF
done
new "sudo -iu amp ampinstmgr status 2>&1 | tail -6"
