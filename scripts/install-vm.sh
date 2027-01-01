#!/usr/bin/env bash
# Install a VM template (amp, fluxer: the ones that import common/modules/disk.nix) with
# nixos-anywhere, with its age key already in place.
#
#   scripts/install-vm.sh <template> <installer-address> [/dev/disk/by-id/...]
#
# 1. Boot the VM from the installer ISO (nix build ./installer) - it takes a DHCP
#    address and lets root in with the deploy key (~/.ssh/nixos-deploy).
# 2. Run this with that address. It lists the VM's disks and asks you to confirm the
#    exact /dev/disk/by-id path; THE WHOLE DISK IS ERASED. (Give Proxmox disks a
#    serial, or use SCSI disks, so they show up under /dev/disk/by-id.)
# 3. nixos-anywhere partitions with common/modules/disk.nix, installs
#    nixosConfigurations.<template> (built on this machine) and copies the host's age
#    key from Vaultwarden (nixos-age/<template>) to /var/lib/sops-nix/key.txt, so
#    sops secrets work on the first boot. The key never enters the Nix store.
# 4. Tags the VM on pve: mcp-managed + nixos + its final address as 50.x (from
#    site-vars.sh), keeping any tags you added yourself (e.g. games). The VMID is found
#    from the installer's MAC address, or set VMID=8xx; it must be in 800-899.
# 5. Remove the ISO and boot: the host comes up on its static address and comin takes
#    over from the repo's main branch.
#
# Settings (environment): VMID=8xx (default: looked up by MAC), PVE=root@<pve>
# (default: root@$IP_PVE, deploy key), SITE_VARS (default ~/projects/nixos-site/site-vars.sh).
# Needs the nixos Vaultwarden account unlocked (NIXOS_BW_SESSION; see scripts/lib-vault.sh).
set -euo pipefail

if ! command -v bw >/dev/null || ! command -v jq >/dev/null; then
  exec nix --extra-experimental-features 'nix-command flakes' shell \
    nixpkgs#bitwarden-cli nixpkgs#jq -c "$0" "$@"
fi

t="${1:?usage: $0 <template> <installer-address> [/dev/disk/by-id/...]}"
addr="${2:?usage: $0 <template> <installer-address> [/dev/disk/by-id/...]}"
disk="${3:-}"
cd "$(dirname "$0")/.."
grep -qs common/modules/disk.nix "$t/nixos/flake.nix" || { echo "error: $t does not import common/modules/disk.nix (LXC templates: scripts/install-lxc.sh)" >&2; exit 1; }

# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
var="IP_$(tr 'a-z-' 'A-Z_' <<<"$t")"
final_ip="${!var:?no address for $t in site-vars.sh ($var)}"
ip_tag="${final_ip#*.*.}"
pve="${PVE:-root@$IP_PVE}"

# shellcheck source=scripts/lib-ssh.sh
. scripts/lib-ssh.sh
# shellcheck source=scripts/lib-vault.sh
. scripts/lib-vault.sh
target="root@$addr"
deploy_ssh_check "$target" || exit 1
deploy_ssh_check "$pve" || exit 1
vault_require_unlocked

# Which VM is this? Match the installer's NIC MAC against pve's VM configs.
if [ -z "${VMID:-}" ]; then
  for mac in $(ssh "$target" 'cat /sys/class/net/e*/address 2>/dev/null'); do
    VMID=$(ssh "$pve" "grep -ilE '^net[0-9]+:.*=$mac(,|\$)' /etc/pve/qemu-server/*.conf" 2>/dev/null |
      head -1 | sed -nE 's|.*/([0-9]+)\.conf$|\1|p')
    [ -n "$VMID" ] && break
  done
  [ -n "${VMID:-}" ] || { echo "error: no VM on pve has the installer's MAC; set VMID=" >&2; exit 1; }
fi
[[ "$VMID" =~ ^8[0-9][0-9]$ ]] || { echo "error: VM $VMID is outside 800-899; not installing" >&2; exit 1; }
echo "== VM $VMID on pve: $(ssh "$pve" "qm config $VMID | sed -n 's/^name: //p'")"

echo "== disks on $addr"
ssh "$target" 'lsblk -d -o NAME,SIZE,TYPE,MODEL,SERIAL; echo; ls -l /dev/disk/by-id/ 2>/dev/null | grep -v -- "-part[0-9]" | sed -n "2,\$p"'
echo
if [ -z "$disk" ]; then
  read -rp "Disk to ERASE and install on (/dev/disk/by-id/...): " disk
fi
case "$disk" in
/dev/disk/by-id/*) ;;
*) echo "error: give the disk as /dev/disk/by-id/... (not $disk)" >&2; exit 1 ;;
esac
ssh "$target" "test -b $(printf %q "$disk")" || { echo "error: $disk does not exist on $addr" >&2; exit 1; }
ssh "$target" "lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS $(printf %q "$disk")"
read -rp "Type '$t $disk' to erase it and install $t: " answer
[ "$answer" = "$t $disk" ] || { echo "aborted" >&2; exit 1; }

tmp="$(mktemp -d)"
chmod 700 "$tmp"
trap 'find "$tmp" -type f -exec shred -u {} + 2>/dev/null; rm -rf "$tmp"' EXIT
install -d -m 0700 "$tmp/extra/var/lib/sops-nix"
vault_get_key "$t" "$tmp/extra/var/lib/sops-nix/key.txt" ||
  { echo "error: no nixos-age/$t in the vault - run scripts/age-keys.sh $t" >&2; exit 1; }
chmod 0400 "$tmp/extra/var/lib/sops-nix/key.txt"

NIX_CONFIG="access-tokens = github.com=$(gh auth token)
experimental-features = nix-command flakes${NIX_CONFIG:+
$NIX_CONFIG}"
export NIX_CONFIG
nix run github:nix-community/nixos-anywhere -- \
  --flake "$PWD/$t/nixos#$t" \
  --target-host "$target" \
  --disk main "$disk" \
  --extra-files "$tmp/extra" \
  "${DEPLOY_SSH_ARGS[@]}"

# Tags: keep the user's own, drop any old address tag (50.x), add ours.
old_tags=$(ssh "$pve" "qm config $VMID | sed -n 's/^tags: //p'")
tags=$(tr ';, ' '\n' <<<"$old_tags" | grep -vE '^$|^[0-9]+\.[0-9]+$|^(mcp-managed|nixos)$' || true)
tags=$(printf '%s\n' mcp-managed nixos "$ip_tag" $tags | paste -sd';')
ssh "$pve" "qm set $VMID --tags '$tags'" >/dev/null
echo "== tagged VM $VMID: $tags"

echo
echo "Installed $t. Remove the installer ISO from the VM and boot it; it comes up on its"
echo "static address and comin follows main from there."
