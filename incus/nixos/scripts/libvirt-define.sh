#!/usr/bin/env bash
# Define (or redefine) the incus-desktop VM as the libvirt domain `incus` on
# qemu:///system, so it shows in virt-manager and runs without a terminal.
#
#   ./scripts/libvirt-define.sh          # as your user (in group libvirt), not root
#   IGPU_PCI=0000:74:00 ./scripts/libvirt-define.sh   # iGPU at another host address
#   virsh -c qemu:///system start incus  # or Run in virt-manager
#
# It builds .#incus-desktop's VM runner and copies its hardware into the domain:
# 12 cores / 32 GB, q35, cpu host, root disk /var/lib/incus-desktop/incus.qcow2,
# the raw NVMe pool disk, the iGPU (pinned at guest 00:06.0) + its audio (host address
# 0000:71:00.{0,1} unless IGPU_PCI=<domain>:<bus>:<slot> says otherwise; `lspci -nn | grep
# -i radeon` shows it, and it can differ between the OSes you boot), the guest
# VFCT table, a bridged NIC on br0. Like the runner, it boots the kernel directly
# from this machine's /nix/store, shared into the guest over virtiofs, so:
#   - rerun this after every change to the flake (store paths change); it redefines
#     the domain, which takes effect at the next start of the VM;
#   - ./result-desktop-vm is the GC root that keeps those paths alive: leave it.
set -euo pipefail
[ "$(id -u)" -ne 0 ] || { echo "run as your user, not root" >&2; exit 1; }
cd "$(dirname "$0")/.."

nix build .#nixosConfigurations.incus-desktop.config.system.build.vm -o result-desktop-vm
runner=$(readlink -f result-desktop-vm)/bin/run-incus-vm

pick() { local m; m=$(grep -oE -- "$1" "$runner" | head -1); echo "${m#"$2"}"; }
toplevel=$(pick '/nix/store/[a-z0-9]{32}-nixos-system-[^/ ]+' '')
initrd=$(pick '-initrd /nix/store/[^ ]+' '-initrd ')
reginfo=$(pick 'regInfo=[^ ]+' '')
mem=$(pick '-m [0-9]+' '-m ')
cpus=$(pick '-smp [0-9]+' '-smp ')
mac=$(pick 'mac=[0-9a-f:]{17}' 'mac=')
pool=$(pick 'drive file=/dev/[^,]+' 'drive file=')
rom=$(pick 'romfile=[^,]+' 'romfile=')
vfct=$(pick 'acpitable file=[^ ]+' 'acpitable file=')
for v in toplevel initrd reginfo mem cpus mac pool rom vfct; do
  [ -n "${!v}" ] || { echo "could not read $v from $runner" >&2; exit 1; }
done
cmdline="$(cat "$toplevel/kernel-params") init=$toplevel/init $reginfo console=tty0 console=ttyS0,115200n8"

# Host PCI address of the iGPU (function 0) and its HDMI audio (function 1).
igpu=${IGPU_PCI:-0000:71:00}
[[ $igpu =~ ^([0-9a-f]{4}):([0-9a-f]{2}):([0-9a-f]{2})$ ]] || { echo "IGPU_PCI must look like 0000:71:00" >&2; exit 1; }
pci_domain=${BASH_REMATCH[1]} pci_bus=${BASH_REMATCH[2]} pci_slot=${BASH_REMATCH[3]}
[ -e "/sys/bus/pci/devices/$igpu.0" ] || { echo "no PCI device $igpu.0 on this host (check lspci -nn)" >&2; exit 1; }

state=/var/lib/incus-desktop
[ -e "$state/incus.qcow2" ] || { echo "$state/incus.qcow2 missing: start the VM once with scripts/run-desktop-vm.sh" >&2; exit 1; }
sudo mkdir -p "$state/shared" "$state/xchg"

# Keep the UUID of an existing domain: libvirt refuses to redefine a name without it.
uuid=$(virsh -c qemu:///system domuuid incus 2>/dev/null || true)
uuid_xml=${uuid:+<uuid>$uuid</uuid>}

xml=$(mktemp)
trap 'rm -f "$xml"' EXIT
cat >"$xml" <<EOF
<domain type='kvm'>
  <name>incus</name>
  $uuid_xml
  <description>NixOS Incus host (~/projects/nixOS-templates/incus/nixos, incus-desktop). Defined by scripts/libvirt-define.sh: rerun it after rebuilding.</description>
  <memory unit='MiB'>$mem</memory>
  <vcpu>$cpus</vcpu>
  <memoryBacking>
    <source type='memfd'/>
    <access mode='shared'/>
  </memoryBacking>
  <os>
    <type arch='x86_64' machine='q35'>hvm</type>
    <kernel>$toplevel/kernel</kernel>
    <initrd>$initrd</initrd>
    <cmdline>$cmdline</cmdline>
    <acpi>
      <table type='raw'>$vfct</table>
    </acpi>
  </os>
  <features><acpi/><apic/></features>
  <cpu mode='host-passthrough' check='none' migratable='off'/>
  <clock offset='utc'/>
  <on_poweroff>destroy</on_poweroff>
  <on_reboot>restart</on_reboot>
  <on_crash>destroy</on_crash>
  <devices>
    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2' cache='writeback'/>
      <source file='$state/incus.qcow2'/>
      <target dev='vda' bus='virtio'/>
      <serial>root</serial>
    </disk>
    <disk type='block' device='disk'>
      <driver name='qemu' type='raw' cache='none' io='native' discard='unmap'/>
      <source dev='$pool'/>
      <target dev='vdb' bus='virtio'/>
      <serial>incus-pool</serial>
    </disk>
    <filesystem type='mount' accessmode='passthrough'>
      <driver type='virtiofs'/>
      <binary><cache mode='always'/></binary>
      <source dir='/nix/store'/>
      <target dir='nix-store'/>
      <readonly/>
    </filesystem>
    <filesystem type='mount' accessmode='passthrough'>
      <driver type='virtiofs'/>
      <source dir='$state/shared'/>
      <target dir='shared'/>
    </filesystem>
    <filesystem type='mount' accessmode='passthrough'>
      <driver type='virtiofs'/>
      <source dir='$state/xchg'/>
      <target dir='xchg'/>
    </filesystem>
    <interface type='bridge'>
      <source bridge='br0'/>
      <mac address='$mac'/>
      <model type='virtio'/>
    </interface>
    <!-- iGPU at guest 00:06.0: the VFCT table above points amdgpu at that address. -->
    <hostdev mode='subsystem' type='pci' managed='yes'>
      <source><address domain='0x$pci_domain' bus='0x$pci_bus' slot='0x$pci_slot' function='0x0'/></source>
      <rom file='$rom'/>
      <address type='pci' domain='0x0000' bus='0x00' slot='0x06' function='0x0'/>
    </hostdev>
    <hostdev mode='subsystem' type='pci' managed='yes'>
      <source><address domain='0x$pci_domain' bus='0x$pci_bus' slot='0x$pci_slot' function='0x1'/></source>
    </hostdev>
    <rng model='virtio'><backend model='random'>/dev/urandom</backend></rng>
    <serial type='pty'><target port='0'/></serial>
    <console type='pty'><target type='serial' port='0'/></console>
    <graphics type='spice' autoport='yes'><listen type='none'/></graphics>
    <video><model type='vga'/></video>
    <input type='tablet' bus='usb'/>
  </devices>
</domain>
EOF

virsh -c qemu:///system define "$xml"
echo "defined domain incus: start it in virt-manager or with: virsh -c qemu:///system start incus"
