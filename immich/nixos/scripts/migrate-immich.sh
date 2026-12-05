#!/usr/bin/env bash
# Move Immich from VM 113 (Ubuntu, Docker Compose in /home/zastra) to the NixOS CT 811.
# Run from the workstation, one step at a time:
#
#   ./scripts/migrate-immich.sh dump              # VM 113: fresh pg_dump, then power off for good
#   ./scripts/migrate-immich.sh copy              # host: library from the VM disk -> /mnt/10tb/immich
#   ./scripts/migrate-immich.sh restore [HOST]    # CT 811: restore the dump, start Immich (default .61)
#   ./scripts/migrate-immich.sh cutover           # CT 811 takes over <immich-ip>
#
# dump:    boots VM 113, stops immich_server + immich_machine_learning (Postgres keeps
#          running), writes `pg_dump -Fc` of the immich DB to /root/immich-migrate.dump
#          inside the VM, then shuts the VM down and sets onboot=0. No secrets are printed.
# copy:    attaches the VM disk read-only (qemu-nbd), rsyncs ~/library (the old /data)
#          to /mnt/10tb/immich owned by 102283 (= immich 2283 in the CT), and copies the
#          dump to the host's /root. The VM disk is never written.
# restore: recreates the immich DB on the CT (owner immich, extensions from the NixOS
#          module), pg_restore --no-owner --role=immich, then starts Immich and compares
#          asset counts with the old DB.
# Rollback before cutover: `qm set 113 --onboot 1 && qm start 113` (its disk is untouched).
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
PVE=root@${IP_PVE}
VM=113
CT=811
QCOW=/mnt/10tb/proxmox/images/113/vm-113-disk-0.qcow2
LIB=/mnt/10tb/immich
DUMP=/root/immich-migrate.dump

case "${1:-}" in
dump)
  ssh "$PVE" "VM=$VM bash -s" <<'EOF'
set -euo pipefail
qm status $VM | grep -q running || qm start $VM
echo "== waiting for the guest agent"
for i in $(seq 1 60); do qm agent $VM ping 2>/dev/null && break; sleep 5; done
qm agent $VM ping
cat > /tmp/immich-dump.sh <<'G'
set -eu
cd /home/zastra
# NOTE (2026-12-03 run): VM 113 runs the stack under *rootless* Docker as zastra
# (lingering user unit; ~/.local/share/docker), which root's `docker` does not see.
# This script used root's daemon, so `compose up database` started a second Postgres
# (same pinned image) on ./postgres while the rootless one was up (~1 min, then the
# VM shut down), and its entrypoint chowned ./postgres to 999. The dump below came
# from that instance. For a re-run, use the rootless daemon instead, e.g.
#   sudo -u zastra XDG_RUNTIME_DIR=/run/user/1000 docker ...
docker compose stop immich-server immich-machine-learning >/dev/null 2>&1 || true
docker compose up -d --quiet-pull database >/dev/null 2>&1
for i in $(seq 1 60); do docker exec immich_postgres pg_isready -U postgres -d immich >/dev/null 2>&1 && break; sleep 5; done
echo "db version: $(docker exec immich_postgres psql -U postgres -d immich -Atc "select value::text from system_metadata where key='version-check-state'" 2>/dev/null | head -c 200)"
echo "last migration: $(docker exec immich_postgres psql -U postgres -d immich -Atc "select name from kysely_migrations order by timestamp desc limit 1" 2>/dev/null)"
echo "extensions:"; docker exec immich_postgres psql -U postgres -d immich -Atc "select '  '||extname||' '||extversion from pg_extension order by 1"
echo "assets: $(docker exec immich_postgres psql -U postgres -d immich -Atc 'select count(*) from asset')"
echo "users:  $(docker exec immich_postgres psql -U postgres -d immich -Atc 'select count(*) from "user"')"
docker exec immich_postgres pg_dump -U postgres -d immich -Fc -f /tmp/immich-migrate.dump
docker cp immich_postgres:/tmp/immich-migrate.dump /root/immich-migrate.dump
chmod 600 /root/immich-migrate.dump
echo "dump: $(stat -c %s /root/immich-migrate.dump) bytes"
cd /home/zastra && docker compose stop >/dev/null 2>&1 || true
sync
G
echo "== in the VM"
qm guest exec $VM --timeout 900 -- bash -c "$(cat /tmp/immich-dump.sh)" \
  | python3 -I -c 'import json,sys; r=json.load(sys.stdin); sys.stdout.write(r.get("out-data","")); sys.stderr.write(r.get("err-data","")); sys.exit(r.get("exitcode",1))'
rm -f /tmp/immich-dump.sh
echo "== VM $VM: onboot=0, shutting down"
qm set $VM --onboot 0
qm shutdown $VM --timeout 180
qm status $VM
EOF
  ;;
copy)
  ssh "$PVE" "VM=$VM QCOW=$QCOW LIB=$LIB DUMP=$DUMP bash -s" <<'EOF'
set -euo pipefail
qm status $VM | grep -q stopped || { echo "VM $VM is not stopped" >&2; exit 1; }
M=/mnt/immich-vm-ro
modprobe nbd max_part=8
NBD=""; for d in /dev/nbd{0..15}; do [ "$(cat /sys/block/${d#/dev/}/size)" = 0 ] && { NBD=$d; break; }; done
[ -n "$NBD" ] || { echo "no free nbd device" >&2; exit 1; }
cleanup() { umount "$M" 2>/dev/null || true; qemu-nbd --disconnect "$NBD" >/dev/null 2>&1 || true; rmdir "$M" 2>/dev/null || true; }
trap cleanup EXIT
qemu-nbd --read-only --connect="$NBD" "$QCOW"; sleep 2
install -d "$M"; mount -o ro,noload "${NBD}p2" "$M"
test -f "$M/home/zastra/compose.yaml"
install -d -o 102283 -g 102283 -m 0700 "$LIB"; setfacl -b "$LIB"
echo "== library -> $LIB"
rsync -aH --numeric-ids --chown=102283:102283 --info=progress2 --no-inc-recursive "$M/home/zastra/library/" "$LIB/"
install -m 0600 "$M/root/immich-migrate.dump" "$DUMP"
echo "== done: $(du -sh "$LIB" | cut -f1) in $LIB; dump $(stat -c %s "$DUMP") bytes"
EOF
  ;;
restore)
  NEW="${2:-${IP_MIGRATE_TMP}}"
  new() { ssh "zastra@$NEW" "$@"; }
  echo "== dump -> CT $CT"
  ssh "$PVE" "pct push $CT $DUMP $DUMP --perms 0600"
  echo "== CT: recreate DB and restore"
  new 'sudo bash -s' <<'EOF'
set -euo pipefail
D=/root/immich-migrate.dump
systemctl stop immich-server immich-machine-learning
sudo -u postgres psql -v ON_ERROR_STOP=1 -q -c "DROP DATABASE IF EXISTS immich WITH (FORCE)" -c "CREATE DATABASE immich OWNER immich"
systemctl restart postgresql-setup   # module's setupSQL: extensions + public schema owner
L=$(mktemp); chmod 644 "$L"
pg_restore -l "$D" | grep -vE ' (EXTENSION|COMMENT - EXTENSION) ' > "$L"
sudo -u postgres pg_restore -d immich --no-owner --role=immich --exit-on-error -L "$L" < "$D"
rm -f "$L"
sudo -u postgres psql -d immich -q -c "ANALYZE"
echo "assets: $(sudo -u immich psql immich -Atc 'select count(*) from asset')"
echo "users:  $(sudo -u immich psql immich -Atc 'select count(*) from "user"')"
systemctl start immich-server immich-machine-learning
for i in $(seq 1 60); do curl -sf http://127.0.0.1:2283/api/server/ping >/dev/null && break; sleep 3; done
echo "ping: $(curl -s http://127.0.0.1:2283/api/server/ping)  version: $(curl -s http://127.0.0.1:2283/api/server/version)"
journalctl -u immich-server -b --no-pager | grep -iE "error|warn" | tail -15 || true
EOF
  ;;
cutover)
  ssh "$PVE" "set -e
    qm status $VM | grep -q stopped
    pct shutdown $CT --timeout 60
    mac=\$(pct config $CT | sed -n 's/.*hwaddr=\([^,]*\).*/\1/p')
    pct set $CT --net0 name=eth0,bridge=vmbr0,firewall=1,gw=${LAN_GATEWAY},hwaddr=\$mac,ip=${IP_IMMICH}/24
    pct start $CT; sleep 8; iptag-run >/dev/null 2>&1 || true
    pct config $CT | grep -E '^(net0|tags|onboot)'; qm config $VM | grep onboot"
  ;;
*) echo "usage: $0 dump | copy | restore [NEW_HOST] | cutover" >&2; exit 2 ;;
esac
