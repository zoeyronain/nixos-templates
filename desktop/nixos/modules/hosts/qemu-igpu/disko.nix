# Disk layout for "qemu-igpu" (shared btrfs layout in ../_btrfs-disk.nix).
# !!! disko WIPES `device`. !!!
# The virtio disk has no serial, so there's no /dev/disk/by-id entry; by-path is
# stable as long as QEMU keeps it at PCI slot 00:05.0 (the 3rd -drive/-device).
{inputs, ...}: {
  configurations.nixos.qemu-igpu.module = {
    imports = [
      inputs.disko.nixosModules.disko
      (import ../_btrfs-disk.nix {
        device = "/dev/disk/by-path/virtio-pci-0000:00:05.0"; # 40G nixos-incus-test.qcow2
        swapSize = "8G";
      })
    ];
  };
}
