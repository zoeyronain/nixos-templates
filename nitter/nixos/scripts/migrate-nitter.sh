#!/usr/bin/env bash
# Move Nitter from CT 109 (Ubuntu, /home/nitter/nitter) to the NixOS CT 810.
#
#   ./scripts/migrate-nitter.sh prepare [NEW_HOST]   # default <migrate-tmp-ip> (temp IP)
#   ./scripts/migrate-nitter.sh cutover              # 109 off, 810 takes over .210
#
# prepare: stops + disables nitter on CT 109, copies
#   /home/nitter/nitter/sessions.jsonl -> /var/lib/secrets/nitter-sessions.jsonl (root 0600)
#   hmacKey from nitter.conf           -> /var/lib/private/nitter/hmac (no newline)
#   then starts nitter on the new CT. Secrets are streamed old -> here -> new, never printed.
#   The Redis cache is not copied; it refills on its own.
# cutover: CT 109 onboot=0 + shutdown; CT 810 moves to <nitter-ip> (keeps its MAC).
# Rollback before cutover: `pct exec 109 -- systemctl enable --now nitter`.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
PVE=root@${IP_PVE}
OLD_CT=109
NEW_CT=810
OLD_DIR=/home/nitter/nitter

case "${1:-}" in
prepare)
  NEW="${2:-${IP_MIGRATE_TMP}}"
  new() { ssh "zastra@$NEW" "$@"; }

  echo "== old: stop + disable nitter (CT $OLD_CT)"
  ssh "$PVE" "pct exec $OLD_CT -- systemctl disable --now nitter"

  echo "== sessions file"
  ssh "$PVE" "pct exec $OLD_CT -- cat $OLD_DIR/sessions.jsonl" \
    | new "sudo install -d -m 0700 /var/lib/secrets && sudo sh -c 'umask 077; cat > /var/lib/secrets/nitter-sessions.jsonl' && echo \"  lines: \$(sudo wc -l /var/lib/secrets/nitter-sessions.jsonl | cut -d' ' -f1)\""

  echo "== hmacKey"
  ssh "$PVE" "pct exec $OLD_CT -- python3 -I -c 'import re,sys; m=re.search(r\"^\s*hmacKey\s*=\s*\\\"([^\\\"]+)\\\"\", open(sys.argv[1]).read(), re.M); sys.stdout.write(m.group(1))' $OLD_DIR/nitter.conf" \
    | new "sudo systemctl stop nitter 2>/dev/null; sudo install -d -m 0700 /var/lib/private && sudo install -d -m 0700 /var/lib/private/nitter && sudo sh -c 'umask 077; cat > /var/lib/private/nitter/hmac' && echo \"  bytes: \$(sudo stat -c %s /var/lib/private/nitter/hmac)\""

  echo "== new: start"
  new 'sudo systemctl start nitter; for i in $(seq 1 30); do c=$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:8080/); [ "$c" = 200 ] && break; sleep 2; done; echo "  / -> $c"; systemctl is-active nitter redis-nitter'
  ;;
cutover)
  ssh "$PVE" "set -e
    pct set $OLD_CT --onboot 0; pct shutdown $OLD_CT --timeout 60
    pct shutdown $NEW_CT --timeout 60
    mac=\$(pct config $NEW_CT | sed -n 's/.*hwaddr=\([^,]*\).*/\1/p')
    pct set $NEW_CT --net0 name=eth0,bridge=vmbr0,firewall=1,gw=${LAN_GATEWAY},hwaddr=\$mac,ip=${IP_NITTER}/24
    pct start $NEW_CT; sleep 8; iptag-run >/dev/null 2>&1 || true
    pct config $NEW_CT | grep -E '^(net0|tags)'; pct config $OLD_CT | grep onboot"
  ;;
*) echo "usage: $0 prepare [NEW_HOST] | cutover" >&2; exit 2 ;;
esac
