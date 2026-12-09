# Host "desktop": picks aspects. Other files in this folder add to the same
# `configurations.nixos.desktop.module` (disk layout, hardware).
{config, ...}: {
  configurations.nixos.desktop.module = {
    imports = with config.flake.modules.nixos; [
      base
      secureboot
      desktop
      amdgpu
      ryzen-smu
      nvidia
      vfio
      uhwmon
      gpu-unlock
      gaming
      dev
    ];

    nixpkgs.hostPlatform = "x86_64-linux";
    networking.hostName = "desktop";

    # The network has no IPv6, but DNS still returns AAAA records: clients that try them
    # first (the Claude CLI, Steam's bootstrap) fail with "Network is unreachable"
    # instead of falling back. Turn IPv6 off and make resolution prefer IPv4.
    networking.enableIPv6 = false;
    environment.etc."gai.conf".text = ''
      precedence ::ffff:0:0/96 100
    '';

    # The CachyOS install's @home subvolume, mounted for the live Waterfox profile
    # (see desktop/waterfox.nix). nofail: boot must not depend on it.
    # Bare metal only: CachyOS is never running then, so the mount is safe. In the
    # KVM test VM the Samsung disk is not passed through (and must not be: two kernels
    # on one btrfs corrupt it), so the unit is skipped there instead of failing.
    fileSystems."/mnt/cachyos-home" = {
      device = "/dev/disk/by-uuid/25268a13-2c25-438e-affa-de1520eabc65";
      fsType = "btrfs";
      options = ["subvol=@home" "noatime" "compress=zstd:1" "nofail"];
    };
    systemd.units."mnt-cachyos\\x2dhome.mount".overrideStrategy = "asDropin";
    systemd.units."mnt-cachyos\\x2dhome.mount".text = ''
      [Unit]
      ConditionVirtualization=!vm
    '';

    # Release of the first install. Don't bump on upgrades.
    system.stateVersion = "26.05";
  };
}
