# Noctalia shell (bar, launcher, notifications, lock, OSD).
# Started by Hyprland (hyprland.lua), not by systemd.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
  noctaliaDir = "${inputs.site}/${site.paths.desktop_noctalia}";
in {
  flake.modules.nixos.desktop = {
    # Backends for Noctalia's Wi-Fi, Bluetooth, power-profile and battery widgets.
    networking.networkmanager.enable = true;
    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
    };
    services.power-profiles-daemon.enable = true;
    services.upower.enable = true;

    nix.settings = {
      extra-substituters = ["https://noctalia.cachix.org"];
      extra-trusted-public-keys = [
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      ];
    };
  };

  flake.modules.homeManager.desktop = {pkgs, ...}: {
    imports = [inputs.noctalia.homeModules.default];

    # The "Hyprland Settings" plugin (installed from Noctalia's plugin manager) checks
    # its config with `luac -p`; it needs the Lua version Hyprland is built against.
    home.packages = [pkgs.lua5_5];

    programs.noctalia = {
      enable = true;
      # Defaults from the private site repo (site.paths.desktop_noctalia); changes
      # made in the settings UI still apply at runtime on top of them.
      # Strings are taken as file contents (a string path would be written as text).
      settings = builtins.readFile "${noctaliaDir}/config.toml";
      customPalettes."spring-toothless-and-stitch-by-tsaoshin-dejgysr-rb" = builtins.readFile "${noctaliaDir}/palettes/spring-toothless-and-stitch-by-tsaoshin-dejgysr-rb.json";
    };
  };
}
