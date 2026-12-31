# `hdr-calibrate [monitor]`: test pictures to find a monitor's HDR limits by eye, like the
# Windows HDR Calibration app. It prints the values for the monitor in the site's
# monitors.lua (max_luminance, min_luminance, sdr_min_luminance, sdr_max_luminance).
# Run it again after changing the HDR mode in the monitor's own menu.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [
      (pkgs.writeShellApplication {
        name = "hdr-calibrate";
        runtimeInputs = with pkgs; [ffmpeg mpv python3];
        text = ''exec python3 -I ${./_hdr-calibrate.py} "$@"'';
      })
    ];
  };
}
