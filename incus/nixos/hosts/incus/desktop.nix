# Incus as a QEMU VM on the desktop (Ryzen 9 9950X, display on the RTX 4080):
#   - storage pool `default` on a whole physical NVMe, passed in raw
#   - the Ryzen iGPU (Radeon 610M, 71:00.0) + its HDMI audio (71:00.1) via VFIO
#
#   nix build .#nixosConfigurations.incus-desktop.config.system.build.vm
#   sudo ./result/bin/run-incus-vm        # from a dedicated dir: root disk ./incus.qcow2
#
# Host prerequisites (already true on 2026-12-04): IOMMU on, both functions bound to
# vfio-pci (kernel cmdline vfio-pci.ids=1002:13c0,1002:1640, iommu=pt), each alone in
# its IOMMU group (29, 30). Plus the iGPU's VBIOS, from the host's ACPI VFCT table
# (scripts/extract-igpu-vbios.py): an iGPU has no ROM of its own. `romfile=` alone
# doesn't work under SeaBIOS (the guest reads SeaBIOS's VGA BIOS shadow at 0xc0000
# instead), so the guest also gets a VFCT table pointing at the iGPU's guest address
# `igpuGuestAddr`, which amdgpu checks first.
#
# !! The pool disk is formatted (btrfs) by Incus on first boot: everything on it is
# lost. Check `poolDisk` and wipe it yourself first (see README).
{ config, lib, ... }:
let
  # The whole NVMe for the pool, by stable ID (not /dev/nvme1n1, which can renumber).
  poolDisk = "/dev/disk/by-id/nvme-WD_BLACK_SN770M_1TB_24142D800026";
  igpu = "0000:71:00.0"; # [1002:13c0] Granite Ridge [Radeon 610M]
  igpuAudio = "0000:71:00.1"; # [1002:1640] Radeon HD Audio
  vbiosRom = "/var/lib/incus-desktop/vbios-1002-13c0.rom";
  # VFCT for the guest; its address must be igpuGuestAddr (00:06.0, the extract default).
  guestVfct = "/var/lib/incus-desktop/vfct-1002-13c0-guest.bin";
  igpuGuestAddr = "0x6"; # bus pcie.0, slot 6, function 0
  lanMac = "52:54:00:50:00:01";
in
{
  # This VM boots the kernel from the desktop's /nix/store and is updated from there
  # (scripts/libvirt-define.sh, then restart the VM), not in place. comin would build
  # nixosConfigurations.incus, the Proxmox image with GRUB on an EFI partition, and fail
  # on this BIOS VM's whole-disk ext4 root, so it stays off here. sops-nix still works:
  # the age key is at /var/lib/sops-nix/key.txt on the guest's qcow2.
  services.comin.enable = lib.mkForce false;

  virtualisation.vmVariant = {
    virtualisation = {
      cores = lib.mkForce 12;
      memorySize = lib.mkForce 32768;
      # On the LAN through the desktop's bridge br0 (NetworkManager, enslaves enp9s0;
      # /etc/qemu/bridge.conf must `allow br0`) instead of user-mode NAT. The guest
      # enslaves this NIC to its own br0 (hosts/incus/default.nix) and gets its address
      # from the router's DHCP; a fixed MAC keeps that lease stable. No port forwards:
      # reach it at its LAN address (ssh, https://<ip>:8443/ui/).
      forwardPorts = lib.mkForce [ ];
      qemu.networkingOptions = lib.mkForce [
        "-netdev bridge,id=lan,br=br0"
        "-device virtio-net-pci,netdev=lan,mac=${lanMac}"
      ];
      qemu.options = [
        # q35 for PCIe passthrough (the runner's default machine is i440fx "pc").
        "-machine q35"
        # Raw NVMe as a virtio disk; inside it's /dev/disk/by-id/virtio-incus-pool.
        "-drive file=${poolDisk},if=none,id=pool,format=raw,cache=none,aio=native,discard=unmap"
        "-device virtio-blk-pci,drive=pool,serial=incus-pool"
        # iGPU + HDMI audio. x-vga=off: no legacy VGA, the guest console stays serial.
        # Fixed guest address, so it matches the VFCT table below.
        "-device vfio-pci,host=${igpu},bus=pcie.0,addr=${igpuGuestAddr},romfile=${vbiosRom},x-vga=off"
        "-device vfio-pci,host=${igpuAudio}"
        "-acpitable file=${guestVfct}"
      ];
    };

    # Pool on the passed-through disk instead of a loop file. It can't come from the
    # preseed: once Incus formats the disk it stores `source` as the filesystem UUID,
    # and a preseed naming the by-id path then fails every later boot ("Pool source
    # cannot be changed"). So incus-desktop-pool creates it once, before the preseed,
    # and the preseed lists it without a source (accepted as a no-op update).
    # A stale ./incus.qcow2 from the plain test VM already has a loop pool `default`.
    virtualisation.incus.preseed.storage_pools = lib.mkForce [
      {
        name = "default";
        driver = "btrfs";
        config = { };
      }
    ];
    systemd.services.incus-desktop-pool = {
      description = "Create Incus pool default on the passed-through NVMe";
      after = [ "incus.service" ];
      requires = [ "incus.service" ];
      before = [ "incus-preseed.service" ];
      requiredBy = [ "incus-preseed.service" ];
      path = [ config.virtualisation.incus.clientPackage ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        incus storage show default >/dev/null 2>&1 && exit 0
        incus storage create default btrfs source=/dev/disk/by-id/virtio-incus-pool
      '';
    };

    # br0 takes the NIC's MAC, so the router's DHCP lease (and any reservation) is
    # for ${lanMac}; otherwise networkd gives the bridge a MAC derived from machine-id.
    systemd.network.netdevs."10-br0".netdevConfig = {
      Name = "br0";
      Kind = "bridge";
      MACAddress = lanMac;
    };

    # amdgpu + firmware for the iGPU, and /dev/dri for Incus `gpu` devices.
    hardware.enableRedistributableFirmware = true;
    hardware.graphics.enable = true;
    boot.kernelModules = [ "amdgpu" ];
  };
}
