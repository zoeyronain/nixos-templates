# Vesktop, the Discord client used before Sunbird (sunbird.nix). Kept as a way back, off by
# default. To use it again: `desktop.vesktop.enable = true;` in hosts/desktop/desktop.nix.
#
# Its settings and login stay in ~/.config/vesktop either way, and the window rules in the
# site repo still know it. Unlike Sunbird it opens the iGPU: close it before worker-node-1
# (Talos) starts.
{
  flake.modules.nixos.desktop = {lib, ...}: {
    options.desktop.vesktop.enable = lib.mkEnableOption "Vesktop next to Sunbird";
  };

  flake.modules.homeManager.desktop = {
    lib,
    osConfig,
    pkgs,
    ...
  }: {
    home.packages = lib.optional osConfig.desktop.vesktop.enable pkgs.vesktop;
  };
}
