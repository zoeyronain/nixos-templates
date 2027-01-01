#!/usr/bin/env bash
# Create a Proxmox LXC from a template, with its age key already in place.
#
#   scripts/install-lxc.sh <template> <vmid>
#
# Settings (environment):
#   IP=<address>            default: the template's address in site-vars.sh. Use a
#                           temporary one (e.g. $IP_MIGRATE_TMP) while the old CT still
#                           holds the real address.
#   CORES=2 MEMORY=2048 SWAP=0 DISK=16 STORAGE=local-lvm
#   EXTRA_PCT_ARGS="..."    anything host-specific (mount points, devices, features);
#                           see the template's README / scripts/migrate-*.sh
#   START=1                 start the CT at the end (default: leave it stopped)
#   PVE=root@<pve>          default: root@$IP_PVE, logged in with the deploy key
#                           (add ~/.ssh/nixos-deploy.pub to root's authorized_keys on
#                           pve, or run once with BOOTSTRAP_SSH=1)
#
# Steps: build nixosConfigurations.<template>.config.system.build.tarball here, upload
# it to pve's template cache, `pct create` (unprivileged, nesting, tags mcp-managed +
# nixos + the final address as 50.x, VMID 800-899, pinned to CCD1), then `pct mount` the stopped CT and write the host's age
# key from Vaultwarden (nixos-age/<template>) to /var/lib/sops-nix/key.txt, owned by
# the container's root. The key never enters the Nix store or the template.
#
# CCD1 pinning: every CT gets `lxc.cgroup2.cpuset.cpus: 6-11,18-23` (the 9900X's
# second CCD; CCD0 is kept for the AMP VM) written into /etc/pve/lxc/<vmid>.conf, and
# the pve hookscript local:snippets/pin-ccd1.sh, which puts that line (and swap: 0)
# back on every start of a CT in 800-899. Hence SWAP defaults to 0.
#
# Needs the nixos Vaultwarden account unlocked (NIXOS_BW_SESSION; see scripts/lib-vault.sh).
set -euo pipefail

# Must match CPUS in pin-ccd1.sh on pve, which would overwrite anything else.
ccd1_cpus="6-11,18-23"
ccd1_hook="local:snippets/pin-ccd1.sh"

if ! command -v bw >/dev/null || ! command -v jq >/dev/null; then
  exec nix --extra-experimental-features 'nix-command flakes' shell \
    nixpkgs#bitwarden-cli nixpkgs#jq -c "$0" "$@"
fi

t="${1:?usage: $0 <template> <vmid>}"
vmid="${2:?usage: $0 <template> <vmid>}"
cd "$(dirname "$0")/.."
[ -f "$t/nixos/flake.nix" ] || { echo "error: no template $t" >&2; exit 1; }
grep -qs common/modules/disk.nix "$t/nixos/flake.nix" && { echo "error: $t is a VM template - use scripts/install-vm.sh" >&2; exit 1; }
[[ "$vmid" =~ ^8[0-9][0-9]$ ]] || { echo "error: VMID must be in 800-899" >&2; exit 1; }

# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
var="IP_$(tr 'a-z-' 'A-Z_' <<<"$t")"
ip="${IP:-${!var:?no address for $t in site-vars.sh ($var); set IP=}}"
# Tag with the host's final address in the short form the other guests use (50.58),
# even when installing on a temporary IP=, which the tag would otherwise keep forever.
final_ip="${!var:-$ip}"
ip_tag="${final_ip#*.*.}"
pve="${PVE:-root@$IP_PVE}"

# shellcheck source=scripts/lib-ssh.sh
. scripts/lib-ssh.sh
# shellcheck source=scripts/lib-vault.sh
. scripts/lib-vault.sh
deploy_ssh_check "$pve" || exit 1
vault_require_unlocked

if ssh "$pve" "pct status $vmid" >/dev/null 2>&1; then
  echo "error: CT $vmid already exists on pve" >&2
  exit 1
fi
if ! ssh "$pve" "test -x /var/lib/vz/snippets/${ccd1_hook#local:snippets/}"; then
  echo "error: hookscript $ccd1_hook is missing or not executable on pve" >&2
  exit 1
fi
if ssh "$pve" "ping -c1 -W1 $ip" >/dev/null 2>&1; then
  echo "error: $ip already answers - set IP= to a free address (e.g. \$IP_MIGRATE_TMP)" >&2
  exit 1
fi

tmp="$(mktemp -d)"
chmod 700 "$tmp"
trap 'find "$tmp" -type f -exec shred -u {} + 2>/dev/null; rm -rf "$tmp"' EXIT
vault_get_key "$t" "$tmp/key.txt" ||
  { echo "error: no nixos-age/$t in the vault - run scripts/age-keys.sh $t" >&2; exit 1; }

echo "== build the container template"
NIX_CONFIG="access-tokens = github.com=$(gh auth token)
experimental-features = nix-command flakes${NIX_CONFIG:+
$NIX_CONFIG}"
export NIX_CONFIG
out="$(nix build --no-link --print-out-paths "$PWD/$t/nixos#nixosConfigurations.$t.config.system.build.tarball")"
tarball="$(find "$out/tarball" -name '*.tar.xz' | head -1)"
name="nixos-$t-$(basename "$out" | cut -c1-12).tar.xz"
ssh "$pve" "test -e /var/lib/vz/template/cache/$name" ||
  scp "$tarball" "$pve:/var/lib/vz/template/cache/$name"

echo "== create CT $vmid ($t, $ip)"
# shellcheck disable=SC2086 # EXTRA_PCT_ARGS is a list of pct options
ssh "$pve" pct create "$vmid" "local:vztmpl/$name" \
  --hostname "$t" --ostype nixos --arch amd64 --unprivileged 1 --features nesting=1 \
  --cores "${CORES:-2}" --memory "${MEMORY:-2048}" --swap "${SWAP:-0}" \
  --rootfs "${STORAGE:-local-lvm}:${DISK:-16}" \
  --net0 "name=eth0,bridge=vmbr0,firewall=1,ip=$ip/$LAN_PREFIXLENGTH,gw=$LAN_GATEWAY,type=veth" \
  --nameserver "$LAN_DNS" --onboot 1 --tags "'mcp-managed;nixos;$ip_tag'" \
  --description "'$t (nixos-templates/$t/nixos); deployed by comin'" \
  --hookscript "$ccd1_hook" ${EXTRA_PCT_ARGS:-}

echo "== pin CT $vmid to CCD1 ($ccd1_cpus)"
# pct has no option for raw lxc.* keys: append the line to the CT's config.
ssh "$pve" "conf=/etc/pve/lxc/$vmid.conf &&
  sed -i '/^lxc\.cgroup2\.cpuset\.cpus:/d' \$conf &&
  echo 'lxc.cgroup2.cpuset.cpus: $ccd1_cpus' >>\$conf &&
  grep -qx 'lxc.cgroup2.cpuset.cpus: $ccd1_cpus' \$conf"

echo "== age key -> /var/lib/sops-nix/key.txt"
# Unprivileged CT: its root is uid/gid 100000 on the host.
root="$(ssh "$pve" "pct mount $vmid" | sed -nE "s/.*mounted at '?([^']+)'?.*/\1/p")"
root="${root:-/var/lib/lxc/$vmid/rootfs}"
# The template has no /var: create each level owned by the CT's root. (A plain
# `install -d` makes /var and /var/lib host-root-owned, i.e. nobody in the CT, and
# NixOS's first activation then fails before it creates any user.)
ssh "$pve" "for d in var var/lib; do [ -d $root/\$d ] || install -d -m 0755 -o 100000 -g 100000 $root/\$d; done &&
  install -d -m 0700 -o 100000 -g 100000 $root/var/lib/sops-nix &&
  install -m 0400 -o 100000 -g 100000 /dev/stdin $root/var/lib/sops-nix/key.txt" <"$tmp/key.txt"
ssh "$pve" "pct unmount $vmid"

if [ "${START:-0}" = 1 ]; then
  ssh "$pve" "pct start $vmid"
  echo "CT $vmid started; it comes up on $ip and comin follows main."
else
  echo "CT $vmid created (stopped). Start it with: pct start $vmid"
fi
