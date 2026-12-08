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

  flake.modules.homeManager.desktop = {
    imports = [inputs.noctalia.homeModules.default];

    programs.noctalia = {
      enable = true;
      # Defaults from the private site repo (site.paths.desktop_noctalia); changes made in the settings UI still apply
      # at runtime on top of them.
      settings = "${noctaliaDir}/config.toml";
      customPalettes."spring-toothless-and-stitch-by-tsaoshin-dejgysr-rb" = "${noctaliaDir}/palettes/spring-toothless-and-stitch-by-tsaoshin-dejgysr-rb.json";
    };
  };
}
