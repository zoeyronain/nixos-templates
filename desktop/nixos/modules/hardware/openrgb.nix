# OpenRGB (RAM, motherboard, keyboard and mouse lighting), with the Effects and
# Hardware Sync plugins. It runs as the logged-in user, started by Hyprland
# (hyprland.lua); its settings and profiles are in ~/.config/OpenRGB.
{
  flake.modules.nixos.desktop = {pkgs, ...}: let
    openrgb = pkgs.openrgb-with-all-plugins;

    # The motherboard's "ASRock LED Controller" also calls itself a joystick, and games
    # take it for a gamepad. This hides its input devices (event*, js*) from everything but
    # root. OpenRGB talks to the chip through hidraw, which stays as it is. The number
    # matters: after OpenRGB's rules (60) and 70-uaccess, which give the user access, and
    # before 73-seat-late, which applies it.
    hideLedJoystick = pkgs.writeTextDir "lib/udev/rules.d/72-asrock-led-no-joystick.rules" ''
      SUBSYSTEM=="input", ATTRS{id/vendor}=="26ce", ATTRS{id/product}=="01a2", ENV{ID_INPUT}="", ENV{ID_INPUT_JOYSTICK}="", ENV{ID_INPUT_KEY}="", TAG-="uaccess", MODE="0600"
    '';
  in {
    environment.systemPackages = [openrgb];
    # Gives the logged-in user access to the devices.
    services.udev.packages = [openrgb hideLedJoystick];
    # The RAM and motherboard lights are on the SMBus.
    hardware.i2c.enable = true;
    boot.kernelModules = ["i2c-piix4"];
  };
}
