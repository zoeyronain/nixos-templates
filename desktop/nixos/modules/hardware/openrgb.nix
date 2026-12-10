# OpenRGB (RAM, motherboard, keyboard and mouse lighting), with the Effects and
# Hardware Sync plugins. It runs as the logged-in user, started by Hyprland
# (hyprland.lua); its settings and profiles are in ~/.config/OpenRGB.
{
  flake.modules.nixos.desktop = {pkgs, ...}: let
    openrgb = pkgs.openrgb-with-all-plugins;
  in {
    environment.systemPackages = [openrgb];
    # Gives the logged-in user access to the devices.
    services.udev.packages = [openrgb];
    # The RAM and motherboard lights are on the SMBus.
    hardware.i2c.enable = true;
    boot.kernelModules = ["i2c-piix4"];
  };
}
