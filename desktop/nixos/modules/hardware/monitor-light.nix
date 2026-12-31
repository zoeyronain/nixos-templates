# `monitor-light COLOR [logo|number|power|all]` sets the lights of the Alienware AW3426DW
# over the video cable (DDC/CI). OpenRGB does not know this monitor. Access to the i2c
# buses comes from openrgb.nix.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [
      (pkgs.writeShellApplication {
        name = "monitor-light";
        runtimeInputs = [pkgs.python3];
        text = ''exec python3 -I ${./_monitor-light.py} "$@"'';
      })
    ];
  };
}
