#!/usr/bin/env bash
# Build the incus-desktop VM as you (Nix is only in your profile, root has none) and
# start it as root (needed for VFIO and the raw NVMe). The run script only uses
# absolute /nix/store paths, so root doesn't need nix to run it.
#
#   ./scripts/run-desktop-vm.sh        # from any shell, as your user (not with sudo)
#
# Root disk: /var/lib/incus-desktop/incus.qcow2. The build link ./result-desktop-vm
# stays next to the flake as a GC root: the VM mounts the host's /nix/store live, so
# its paths must not be garbage-collected while it runs.
set -euo pipefail
[ "$(id -u)" -ne 0 ] || { echo "run this as your user, not root: it builds with your nix and uses sudo itself" >&2; exit 1; }
cd "$(dirname "$0")/.."

nix build .#nixosConfigurations.incus-desktop.config.system.build.vm -o result-desktop-vm
vm=$(readlink -f result-desktop-vm)

for f in vbios-1002-13c0.rom vfct-1002-13c0-guest.bin; do
  sudo test -s "/var/lib/incus-desktop/$f" || { echo "missing /var/lib/incus-desktop/$f: run scripts/extract-igpu-vbios.py first (see README)" >&2; exit 1; }
done
grep -qx 'allow br0' /etc/qemu/bridge.conf || { echo "/etc/qemu/bridge.conf doesn't allow br0 (see README)" >&2; exit 1; }

sudo mkdir -p /var/lib/incus-desktop
cd /var/lib/incus-desktop
exec sudo "$vm/bin/run-incus-vm" -display none -serial mon:stdio
