#!/usr/bin/env bash
# Move the backup Pi-hole from CT 116 (Debian, community script) to CT 814 (NixOS)
# at the same address, <pihole-ip>. Technitium (CT 808, .5) is the primary DNS,
# so only the backup resolver is briefly away during `cutover`.
#
#   ./scripts/migrate-pihole.sh create    # build + upload the template, create CT 814 on
#                                         # the temporary <migrate-tmp-ip>, deploy this flake
#   ./scripts/migrate-pihole.sh data      # copy gravity.db (lists, allow/deny, groups,
#                                         # clients) from CT 116; CT 116 keeps running
#   ./scripts/migrate-pihole.sh cutover   # stop CT 116 (onboot=0, kept), move CT 814 to .162
#
# Not copied: pihole-FTL.db (879 MB query history; stays on CT 116), the old web
# password (CT 814 makes its own: `phpw`), unbound (installed on CT 116 but unused).
# Rollback after cutover: pct stop 814; pct set 814 --onboot 0; pct set 116 --onboot 1; pct start 116
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
cd "$(dirname "$0")/.."
PVE=root@${IP_PVE}
OLD=116
NEW=814
TMP_IP=${IP_MIGRATE_TMP}
IP=${IP_PIHOLE}
TEMPLATE=nixos-pihole-26.11.20261202-x86_64-linux.tar.xz
pve() { ssh "$PVE" "$@"; }

net0() { echo "name=eth0,bridge=vmbr0,firewall=1,gw=${LAN_GATEWAY},ip=$1/24,type=veth"; }
wait_ssh() { for _ in $(seq 1 60); do ssh -o BatchMode=yes -o ConnectTimeout=3 -o StrictHostKeyChecking=accept-new "zastra@$1" true 2>/dev/null && return; sleep 2; done; echo "no ssh on $1" >&2; exit 1; }

create() {
  pve "pct status $NEW" >/dev/null 2>&1 && { echo "CT $NEW already exists" >&2; exit 1; }
  echo "== build + upload template"
  out=$(nix build --no-link --print-out-paths .#nixosConfigurations.pihole.config.system.build.tarball)
  pve "test -e /var/lib/vz/template/cache/$TEMPLATE" ||
    scp "$out"/tarball/*.tar.xz "$PVE:/var/lib/vz/template/cache/$TEMPLATE"
  echo "== create CT $NEW on $TMP_IP"
  pve "pct create $NEW local:vztmpl/$TEMPLATE --hostname pihole --ostype nixos --arch amd64 \
    --unprivileged 1 --features nesting=1 --cores 2 --memory 1024 --swap 0 --hookscript local:snippets/pin-ccd1.sh \
    --rootfs local-lvm:8 --net0 '$(net0 $TMP_IP)' --nameserver ${IP_TECHNITIUM} \
    --onboot 1 --startup order=1 --tags 'adblock;mcp-managed;nixos' \
    --description 'Backup DNS: Pi-hole on NixOS (replaces CT 116). Flake ~/projects/nixOS-templates/pihole/nixos. Primary DNS is Technitium CT 808.' \
    && echo 'lxc.cgroup2.cpuset.cpus: 6-11,18-23' >>/etc/pve/lxc/$NEW.conf \
    && pct start $NEW"
  ssh-keygen -R "$TMP_IP" >/dev/null 2>&1 || true
  wait_ssh "$TMP_IP"
  echo "== deploy flake to /etc/nixos"
  rsync -a --delete --rsync-path='sudo rsync' --chown=root:root ./ "zastra@$TMP_IP:/etc/nixos/"
  ssh "zastra@$TMP_IP" 'sudo nixos-rebuild switch --flake /etc/nixos#pihole 2>&1 | tail -2; systemctl is-active pihole-ftl prometheus-pihole-exporter beszel-agent'
}

data() {
  local host=${1:-$TMP_IP}
  echo "== gravity.db: consistent copy on CT $OLD -> CT $NEW ($host)"
  pve "pct exec $OLD -- pihole-FTL sqlite3 /etc/pihole/gravity.db '.backup /tmp/gravity-migrate.db'"
  ssh "zastra@$host" 'sudo systemctl stop pihole-ftl'
  pve "pct exec $OLD -- cat /tmp/gravity-migrate.db" | zstd -q -T0 |
    ssh "zastra@$host" 'zstd -dq | sudo install -o pihole -g pihole -m 0640 /dev/stdin /var/lib/pihole/gravity.db'
  pve "pct exec $OLD -- rm -f /tmp/gravity-migrate.db"
  echo "== start FTL, rebuild gravity from the lists"
  ssh "zastra@$host" 'sudo systemctl start pihole-ftl && sudo systemctl restart pihole-ftl-setup; sudo -u pihole pihole -g 2>&1 | tail -4
    ftl=$(systemctl show -p ExecStart --value pihole-ftl | grep -o "/nix/store/[^ ;]*/bin/pihole-FTL" | head -1)
    q() { sudo -u pihole "$ftl" sqlite3 /var/lib/pihole/gravity.db "$1"; }
    echo "adlists $(q "select count(*) from adlist") domainlist $(q "select count(*) from domainlist") groups $(q "select count(*) from \"group\"") clients $(q "select count(*) from client") gravity $(q "select count(distinct domain) from gravity")"'
}

cutover() {
  echo "== stop CT $OLD (kept, onboot=0)"
  pve "pct set $OLD --onboot 0 && pct shutdown $OLD --timeout 60"
  echo "== CT $NEW -> $IP"
  pve "pct set $NEW --net0 '$(net0 $IP)' --tags '50.162;adblock;mcp-managed;nixos' && pct reboot $NEW"
  ssh-keygen -R "$IP" >/dev/null 2>&1 || true
  wait_ssh "$IP"
  ssh "zastra@$IP" 'for i in $(seq 1 30); do dig +short +time=1 @127.0.0.1 example.com | grep -q . && break; sleep 2; done
    echo "example.com: $(dig +short @${IP_PIHOLE} example.com | head -1)  doubleclick.net: $(dig +short @${IP_PIHOLE} doubleclick.net | head -1)"
    systemctl is-active pihole-ftl prometheus-pihole-exporter beszel-agent; curl -s localhost:9617/metrics | grep -m1 "^pihole_domains_being_blocked"'
}

cmd="${1:?usage: $0 create|data|cutover}"; shift; "$cmd" "$@"
