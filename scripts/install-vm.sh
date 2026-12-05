#!/usr/bin/env bash
# Install a VM template (amp, fluxer, incus: the ones with modules/disk.nix) with
# nixos-anywhere, with its age key already in place.
#
#   scripts/install-vm.sh <template> <installer-address> [/dev/disk/by-id/...]
#
# 1. Boot the VM from the installer ISO (nix build ./installer) - it takes a DHCP
#    address and lets root in with the deploy key (~/.ssh/nixos-deploy).
# 2. Run this with that address. It lists the VM's disks and asks you to confirm the
#    exact /dev/disk/by-id path; THE WHOLE DISK IS ERASED. (Give Proxmox disks a
#    serial, or use SCSI disks, so they show up under /dev/disk/by-id.)
# 3. nixos-anywhere partitions with modules/disk.nix, installs
#    nixosConfigurations.<template> (built on this machine) and copies the host's age
#    key from Vaultwarden (nixos-age/<template>) to /var/lib/sops-nix/key.txt, so
#    sops secrets work on the first boot. The key never enters the Nix store.
# 4. Remove the ISO and boot: the host comes up on its static address and comin takes
#    over from the repo's main branch.
#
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
[ -f "$t/nixos/modules/disk.nix" ] || { echo "error: $t has no modules/disk.nix (LXC templates: scripts/install-lxc.sh)" >&2; exit 1; }

# shellcheck source=scripts/lib-ssh.sh
. scripts/lib-ssh.sh
# shellcheck source=scripts/lib-vault.sh
. scripts/lib-vault.sh
target="root@$addr"
deploy_ssh_check "$target" || exit 1
vault_require_unlocked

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

echo
echo "Installed $t. Remove the installer ISO from the VM and boot it; it comes up on its"
echo "static address and comin follows main from there."
