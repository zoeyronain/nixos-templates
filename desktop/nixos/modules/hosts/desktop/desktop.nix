# Host "desktop": picks aspects. Other files in this folder add to the same
# `configurations.nixos.desktop.module` (disk layout, hardware).
{config, ...}: {
  configurations.nixos.desktop.module = {
    imports = with config.flake.modules.nixos; [
      base
      desktop
      amdgpu
      nvidia
      vfio
      gaming
      dev
    ];

    nixpkgs.hostPlatform = "x86_64-linux";
    networking.hostName = "desktop";

    # Release of the first install. Don't bump on upgrades.
    system.stateVersion = "26.05";
  };
}
