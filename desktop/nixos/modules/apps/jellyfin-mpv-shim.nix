# The shim opens its own mpv window, so mpv can pass HDR through to the compositor:
# gpu-next on the Wayland Vulkan context sends the video's colour space (PQ/BT.2020) to
# Hyprland, which switches the monitor to HDR (the monitor needs `cm = hdr`). The shim
# writes an empty mpv.conf on first run, hence `force`.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [pkgs.jellyfin-mpv-shim];
    xdg.configFile."jellyfin-mpv-shim/mpv.conf" = {
      force = true;
      text = ''
        vo=gpu-next
        gpu-api=vulkan
        gpu-context=waylandvk
        target-colorspace-hint=yes
      '';
    };
  };
}
