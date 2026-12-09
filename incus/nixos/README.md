# incus — NixOS + Home Manager (Incus + web UI)

Incus (system containers and VMs) with its web UI, as a Proxmox **VM** image. **Retired:** the Incus server no longer exists and this is no longer a deploy host
(`.retired` marks it; the scripts skip it). The files are kept for reference. Earlier note: no
VMID or address was ever assigned. Tested locally on 2026-12-04 (see "Test locally").

```
flake.nix                    nixos-26.11 + home-manager release-26.11, host `incus`
hosts/incus/default.nix      base system, br0 LAN bridge (static address), admin user, test-VM settings
hosts/incus/hardware-configuration.nix   Proxmox VMA image: OVMF, 4 cores, 8 GB, cpu=host
modules/incus.nix            Incus LTS + UI, preseed (pool, networks, profiles), firewall
home/default.nix             Home Manager: zsh, starship, git, Incus aliases
MIGRATION.md                 runbook: moving pve guests onto this Incus (plan, not run)
```

## What it sets up
- **Incus 7.0.2 LTS** (`incus-lts`, the module default; set `virtualisation.incus.package =
  pkgs.incus` for 7.x feature releases) and **incus-ui-canonical 0.23.1.1**.
- **API + web UI:** `https://<host>:8443/ui/` (self-signed cert).
- **Storage pool `default`:** btrfs on a sparse 100 GiB loop file in `/var/lib/incus`. For real use,
  give the VM a second disk and set `config.source = "/dev/disk/by-id/..."` **before first boot**
  (preseed creates pools but never moves them).
- **Networks/profiles:**
  - `default`: NIC on `incusbr0` (NAT, 10.100.0.1/24, DHCP + DNS from Incus); 20 GiB root.
  - `lan`: NIC bridged onto `br0`, so the instance sits on <lan-cidr> and gets an address
    from the router's DHCP. Use `incus launch <image> <name> -p lan`.
- The host's NIC is enslaved to `br0`, which has the host's static address (`site.ip.incus`,
  gateway and DNS from `site.lan`). No template uses DHCP.
- Preseed runs at every boot/rebuild: it creates or updates these, never deletes anything made by
  hand or in the UI.
- `zastra` is in `incus-admin` (full local control without sudo).

## Web UI login
The UI authenticates with a browser client certificate:
1. Open `https://<host>:8443/ui/` and accept the self-signed certificate.
2. Choose to create a new certificate; the UI generates one for you to import into the browser.
3. On the host, make a one-time trust token: `incus config trust add <name>` (alias `itoken`),
   and paste it into the UI.

## Test locally (no Proxmox)
```sh
nix build .#nixosConfigurations.incus.config.system.build.vm
mkdir -p /tmp/incus-vm && cd /tmp/incus-vm
<result>/bin/run-incus-vm -display none     # disk incus.qcow2 in the current dir
ssh -p 2222 zastra@127.0.0.1                 # host port 2222 -> guest 22
# UI: https://127.0.0.1:18443/ui/            # host port 18443 -> guest 8443
```
The test VM passes `-cpu host`, so Incus VMs run nested. Result on 2026-12-04: the preseed applied, the
UI loaded, a Debian 13 container and a Debian 13 VM both started, got 10.100.0.x addresses and
resolved DNS. User-mode networking means the `lan` profile isn't meaningful in the test VM.

## Desktop VM: NVMe storage pool + AMD iGPU passthrough
`nixosConfigurations.incus-desktop` = the same host plus `hosts/incus/desktop.nix`: 12 cores,
32 GB, q35, `-cpu host`, the whole WD_BLACK SN770M 1 TB (`nvme1n1`) as the Incus pool (btrfs), and
the Ryzen 9950X iGPU (Radeon 610M `71:00.0` + HDMI audio `71:00.1`) via VFIO. The display stays on
the RTX 4080.

Host state this relies on (true on 2026-12-04): `iommu=pt` and `vfio-pci.ids=1002:13c0,1002:1640`
on the kernel command line, both functions bound to vfio-pci, each alone in IOMMU group 29 / 30.

One-time setup (destroys everything on that NVMe, which held a Windows install):
```sh
sudo umount /mnt/iso                                           # nvme1n1p3 (Windows "OS") is mounted there
set D /dev/disk/by-id/nvme-WD_BLACK_SN770M_1TB_24142D800026   # fish (bash: D=...)
sudo wipefs -a $D-part(seq 5) $D                               # filesystem signatures, then the GPT
# remove /mnt/iso from /etc/fstab (or its mount unit) if it's there
sudo python3 -I scripts/extract-igpu-vbios.py 1002:13c0 /var/lib/incus-desktop
```
The iGPU has no ROM of its own: the firmware publishes its VBIOS in the ACPI VFCT table. The script
writes the image (`vbios-1002-13c0.rom`, for `romfile=`) and a guest VFCT table
(`vfct-1002-13c0-guest.bin`, for `-acpitable`) re-addressed to the iGPU's fixed guest slot
`00:06.0`. The table is what makes it work: with `romfile=` alone, amdgpu in the guest reads
SeaBIOS's VGA BIOS shadow at `0xc0000` and fails with "Unable to locate a BIOS ROM" (seen
2026-12-04).

Run it under libvirt (shows in virt-manager as `incus`, keeps running with no terminal open):
```sh
./scripts/libvirt-define.sh                # as your user: builds, then (re)defines the domain
virsh -c qemu:///system start incus        # or Run in virt-manager; console = serial (ttyS0)
virsh -c qemu:///system autostart incus    # optional: start with the desktop
```
The domain boots the kernel straight from this machine's `/nix/store` (virtiofs), like the
NixOS VM runner it's derived from. So after every flake change rerun `libvirt-define.sh`, then
shut the VM down and start it again (a guest reboot keeps the old kernel). `./result-desktop-vm` is
the GC root for those store paths: don't delete it, and don't `nix-collect-garbage` it away.
`./scripts/run-desktop-vm.sh` still runs the same VM in a terminal, but never both at once.

LAN address: static `site.ip.incus` on the guest's br0 (MAC 52:54:00:50:00:01). `ssh zastra@<ip>`, `https://<ip>:8443/ui/`.

LAN bridge on the desktop (one-time; NetworkManager, same static .39 moved onto br0):
```sh
nmcli con add type bridge ifname br0 con-name br0 bridge.stp no \
  ipv4.method manual ipv4.addresses <openlinkhub-ip>/24 ipv4.gateway <gateway-ip> \
  ipv4.dns "<technitium-ip>,1.1.1.1,8.8.8.8" ipv6.method disabled
nmcli con add type bridge-slave ifname enp9s0 master br0 con-name br0-enp9s0
nmcli con down "Wired connection 1"; nmcli con up br0
nmcli con mod "Wired connection 1" connection.autoconnect no
echo "allow br0" | sudo tee -a /etc/qemu/bridge.conf
```
Undo: `nmcli con mod "Wired connection 1" connection.autoconnect yes; nmcli con up "Wired connection 1"; nmcli con delete br0 br0-enp9s0`.
Inside: `ls /dev/dri` (card + renderD128 for the iGPU), `incus storage info default` (the pool on
`/dev/disk/by-id/virtio-incus-pool`). Give an instance the GPU with
`incus config device add <name> igpu gpu gputype=physical`.
- The pool is created by `incus-desktop-pool.service` on first boot, not by the preseed: after
  formatting, Incus stores the pool's `source` as the btrfs UUID, and a preseed naming the disk
  path would fail on every later boot. Don't reuse an `incus.qcow2` from the plain test VM: it
  already has a loop pool `default`.
- AMD iGPUs often don't reset cleanly: if a second VM start fails to bring up amdgpu, reboot the host.
- The VM is on the LAN through the desktop's `br0`, so the `lan` profile works: those instances
  get their own <lan-prefix>.x addresses from the router.

## Deploying to Proxmox (later)
```sh
nix build .#nixosConfigurations.incus.config.system.build.VMA     # vzdump-qemu-incus.vma.zst
```
Pick a free VMID in 800–899, copy the file to `/var/lib/vz/dump/vzdump-qemu-<vmid>-<date>.vma.zst`,
`qmrestore ... <vmid> --storage local-lvm`, then (like VM 813): set
`--net0 virtio,bridge=vmbr0` (the image has a zero MAC), add `efidisk0`, `--boot order=virtio0`,
resize `virtio0`, add a data disk if wanted, check `cpu: host` for nested VMs, and tag it
`mcp-managed`. Then `rsync` this flake to `/etc/nixos` so `rebuild` works on the box.
