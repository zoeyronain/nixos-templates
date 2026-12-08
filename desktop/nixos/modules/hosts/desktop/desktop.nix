# Host "desktop": picks aspects. Other files in this folder add to the same
# `configurations.nixos.desktop.module` (disk layout, hardware).
{config, ...}: {
  configurations.nixos.desktop.module = {
    imports = with config.flake.modules.nixos; [
      base
      secureboot
      desktop
      amdgpu
      nvidia
      vfio
      uhwmon
      gaming
      dev
    ];

    nixpkgs.hostPlatform = "x86_64-linux";
    networking.hostName = "desktop";

    # The CachyOS install's @home subvolume, mounted for the live Waterfox profile
    # (see desktop/waterfox.nix). nofail: boot must not depend on it.
    fileSystems."/mnt/cachyos-home" = {
      device = "/dev/disk/by-uuid/25268a13-2c25-438e-affa-de1520eabc65";
      fsType = "btrfs";
      options = ["subvol=@home" "noatime" "compress=zstd:1" "nofail"];
    };

    # Release of the first install. Don't bump on upgrades.
    system.stateVersion = "26.05";
  };
}
