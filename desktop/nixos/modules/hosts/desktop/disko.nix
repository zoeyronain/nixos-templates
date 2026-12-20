# Disk layout for "desktop" (shared btrfs layout in ../_btrfs-disk.nix).
# !!! Set `device` to YOUR disk before running disko — it WIPES that disk. !!!
# Find it with `lsblk -o NAME,SIZE,MODEL` or `ls -l /dev/disk/by-id/`.
{inputs, ...}: {
  configurations.nixos.desktop.module = {
    imports = [
      inputs.disko.nixosModules.disko
      (import ../_btrfs-disk.nix {
        name = "samsung";
        device = "/dev/disk/by-id/nvme-Samsung_SSD_990_EVO_Plus_4TB_S7U8NJ0XB24958A";
      })
    ];
  };
}
