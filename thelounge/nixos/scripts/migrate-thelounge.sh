#!/usr/bin/env bash
# Move The Lounge from CT 105 (Debian, 4.6.0-pre.2, run as zastra from
# /home/zastra/.thelounge) to CT 815 (NixOS, nixpkgs 4.5.2, /var/lib/thelounge) at
# the same address, <thelounge-ip> (the edge proxies thelounge.<lab-domain> there).
#
#   ./scripts/migrate-thelounge.sh create   # template upload, CT 815 on the temporary .61
#   ./scripts/migrate-thelounge.sh seed     # copy uploads/ (11 GB) while CT 105 keeps running
#   ./scripts/migrate-thelounge.sh cutover  # stop The Lounge on CT 105, copy the rest + new
#                                           # uploads, downgrade the SQLite logs, start CT 815,
#                                           # stop CT 105 (onboot=0, kept), move CT 815 to .134
#
# Only /home/zastra/.thelounge is live. /etc/thelounge and ~/.thelounge/thelounge are
# stale copies from 2026-11-19 and are not copied.
#
# Version: 4.6.0-pre.2 had migrated the message DBs to schema 1784073600000 (adds
# messages.msgid); 4.5.2 refuses newer schemas. `downgrade` applies the rollback
# statements the newer version stored in each DB (rollback_steps), exactly like
# The Lounge's own downgrade_to(): it drops the msgid index + column, nothing else.
#
# Rollback: pct stop 815; pct set 815 --onboot 0; pct set 105 --onboot 1; pct start 105
# (CT 105 still has its own, un-downgraded data.)
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
cd "$(dirname "$0")/.."
PVE=root@${IP_PVE}
OLD=105
NEW=815
TMP_IP=${IP_MIGRATE_TMP}
IP=${IP_THELOUNGE}
SRC=/home/zastra/.thelounge
DEST=/var/lib/thelounge
MARK=/root/thelounge-seed.marker
TEMPLATE=nixos-thelounge-26.11.20261202-x86_64-linux.tar.xz
pve() { ssh "$PVE" "$@"; }
old() { pve "pct exec $OLD -- $*"; }

net0() { echo "name=eth0,bridge=vmbr0,firewall=1,gw=${LAN_GATEWAY},ip=$1/24,type=veth"; }
wait_ssh() { for _ in $(seq 1 60); do ssh -o BatchMode=yes -o ConnectTimeout=3 -o StrictHostKeyChecking=accept-new "zastra@$1" true 2>/dev/null && return; sleep 2; done; echo "no ssh on $1" >&2; exit 1; }
# -n: host is called inside pipelines (`... | ssh "zastra@$(host)"`); without it this
# ssh would read the tar stream from stdin.
host() { ssh -n "$PVE" "pct config $NEW | grep -q 'ip=$IP/' && echo $IP || echo $TMP_IP"; }

create() {
  pve "pct status $NEW" >/dev/null 2>&1 && { echo "CT $NEW already exists" >&2; exit 1; }
  echo "== build + upload template"
  out=$(nix build --no-link --print-out-paths .#nixosConfigurations.thelounge.config.system.build.tarball)
  pve "test -e /var/lib/vz/template/cache/$TEMPLATE" ||
    scp "$out"/tarball/*.tar.xz "$PVE:/var/lib/vz/template/cache/$TEMPLATE"
  echo "== create CT $NEW on $TMP_IP"
  pve "pct create $NEW local:vztmpl/$TEMPLATE --hostname thelounge --ostype nixos --arch amd64 \
    --unprivileged 1 --features nesting=1 --cores 2 --memory 2048 --swap 0 --hookscript local:snippets/pin-ccd1.sh \
    --rootfs local-lvm:32 --net0 '$(net0 $TMP_IP)' --nameserver ${IP_TECHNITIUM} \
    --onboot 1 --tags 'irc;mcp-managed;nixos' \
    --description 'The Lounge (web IRC), thelounge.${DOMAIN_LAB}. NixOS, replaces CT 105. Flake ~/projects/nixOS-templates/thelounge/nixos.' \
    && echo 'lxc.cgroup2.cpuset.cpus: 6-11,18-23' >>/etc/pve/lxc/$NEW.conf \
    && pct start $NEW"
  ssh-keygen -R "$TMP_IP" >/dev/null 2>&1 || true
  wait_ssh "$TMP_IP"
  echo "== deploy flake to /etc/nixos (thelounge stays stopped until cutover)"
  rsync -a --delete --rsync-path='sudo rsync' --chown=root:root ./ "zastra@$TMP_IP:/etc/nixos/"
  ssh "zastra@$TMP_IP" 'sudo nixos-rebuild switch --flake /etc/nixos#thelounge 2>&1 | tail -1; sudo systemctl stop thelounge'
}

# CT 105's files, read on the Proxmox host through the running container's root
# (/proc/<pid>/root), so `find`/`tar` there don't depend on the CT's tools.
oldroot="/proc/\$(lxc-info -n $OLD -p -H)/root"
# tar from CT 105 into $DEST on the new CT (owners dropped; chowned at cutover).
copy() { # copy <tar args...>
  pve "tar -C $oldroot$SRC $*" | ssh "zastra@$(host)" "sudo tar -C $DEST --no-same-owner -xf -"
}
# Every file under the given dirs on CT 105 must exist on the new CT with the same
# size. Extra files on the new side (deleted on CT 105 after the seed, e.g. pruned
# link previews) are only reported: tar never deletes.
verify() { # verify <dir...>
  local a b missing extra
  a=$(mktemp) b=$(mktemp)
  pve "cd $oldroot$SRC && find $* -type f -printf '%p %s\n'" | sort > "$a"
  ssh -n "zastra@$(host)" "sudo sh -c \"cd $DEST && find $* -type f -printf '%p %s\\\\n'\"" | sort > "$b"
  missing=$(comm -23 "$a" "$b" | wc -l) extra=$(comm -13 "$a" "$b" | wc -l)
  rm -f "$a" "$b"
  if [ "$missing" -eq 0 ]; then echo "   verified: $* ($extra extra on the new side)"
  else echo "   MISMATCH: $missing files missing or different on the new side: $*" >&2; return 1; fi
}

seed() {
  echo "== seed uploads/ while CT $OLD runs (marker $MARK)"
  old "touch $MARK"
  ssh "zastra@$(host)" "sudo systemctl stop thelounge; sudo install -d -o thelounge -g thelounge -m 0700 $DEST"
  copy -cf - uploads
  ssh "zastra@$(host)" "sudo du -sh $DEST/uploads; sudo find $DEST/uploads -type f | wc -l"
  verify uploads || echo "   (uploads added while copying are picked up at cutover)"
}

downgrade() {
  ssh "zastra@$(host)" 'sudo bash -s' <<'EOF'
set -euo pipefail
pkg=$(readlink -f "$(command -v thelounge)" | sed "s|/bin/thelounge||")
target=$(grep -rhoE "currentSchemaVersion = [0-9]+" "$pkg"/lib/node_modules/thelounge/dist/server/plugins/messageStorage/sqlite.js | grep -oE "[0-9]+$")
for db in /var/lib/thelounge/logs/*.sqlite3; do
  v=$(sqlite3 "$db" "select value from options where name='schema_version'")
  if [ "$v" -le "$target" ]; then echo "$(basename "$db"): schema $v, ok"; continue; fi
  sqlite3 "$db" "select count(*) from rollback_steps rs join migrations m on m.id=rs.migration_id where m.version > $target and m.rollback_forbidden" | grep -qx 0 ||
    { echo "$db: rollback forbidden" >&2; exit 1; }
  sql=$(sqlite3 "$db" "select rs.statement || ';' from rollback_steps rs join migrations m on m.id=rs.migration_id where m.version > $target order by m.version desc, rs.step asc")
  echo "$(basename "$db"): schema $v -> $target: $(echo "$sql" | tr '\n' ' ')"
  printf 'BEGIN EXCLUSIVE;\n%s\nDELETE FROM migrations WHERE version > %s;\nUPDATE options SET value = %s WHERE name = %s;\nCOMMIT;\n' \
    "$sql" "$target" "'$target'" "'schema_version'" | sqlite3 "$db"
  echo "  now $(sqlite3 "$db" "select value from options where name='schema_version'"), $(sqlite3 "$db" "select count(*) from messages") messages"
done
EOF
}

cutover() {
  local h; h=$(host)
  echo "== stop The Lounge on CT $OLD"
  old "systemctl disable --now thelounge"
  echo "== copy users, logs, storage, vapid.json, packages + uploads newer than the seed"
  copy -cf - users logs storage vapid.json packages
  echo "   new uploads since seed: $(pve "cd $oldroot$SRC && find uploads -type f -newer $oldroot$MARK | wc -l")"
  pve "cd $oldroot$SRC && find uploads -type f -newer $oldroot$MARK | tar -cf - -T -" |
    ssh "zastra@$h" "sudo tar -C $DEST --no-same-owner -xf -"
  verify users logs storage packages uploads
  ssh "zastra@$h" "sudo chown -R thelounge:thelounge $DEST && sudo chmod 0700 $DEST/users $DEST/logs"
  echo "== downgrade message DBs to nixpkgs' schema"
  downgrade
  echo "== start The Lounge on CT $NEW"
  ssh "zastra@$h" 'sudo systemctl start thelounge; for i in $(seq 1 30); do curl -s -o /dev/null http://127.0.0.1:9000/ && break; sleep 1; done
    echo "http $(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:9000/)"; journalctl -u thelounge -b --no-pager -o cat | tail -15'
  echo "== CT $OLD off (kept, onboot=0); CT $NEW -> $IP"
  pve "pct set $OLD --onboot 0 && pct shutdown $OLD --timeout 60"
  pve "pct set $NEW --net0 '$(net0 $IP)' --tags '50.134;irc;mcp-managed;nixos' && pct reboot $NEW"
  ssh-keygen -R "$IP" >/dev/null 2>&1 || true
  wait_ssh "$IP"
  ssh "zastra@$IP" 'for i in $(seq 1 30); do curl -s -o /dev/null http://127.0.0.1:9000/ && break; sleep 1; done; echo "http $(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:9000/)"; systemctl is-active thelounge'
}

cmd="${1:?usage: $0 create|seed|cutover|downgrade}"; shift; "$cmd" "$@"
