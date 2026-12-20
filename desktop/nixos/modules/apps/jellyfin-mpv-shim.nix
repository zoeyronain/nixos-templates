# The shim opens its own mpv window, so mpv can pass HDR through to the compositor:
# gpu-next with `target-colorspace-hint` sends the video's colour space (PQ/BT.2020) to
# Hyprland, which switches the monitor to HDR (the monitor needs `cm = hdr`). It has to
# be the OpenGL/Wayland context: on the Vulkan one (waylandvk) NVIDIA loses the surface
# (VK_ERROR_SURFACE_LOST_KHR) when the shim's already-open window switches to the HDR
# swapchain, and nothing plays. `hwdec` here pins NVDEC (the shim's own default is off).
# The shim writes an empty mpv.conf on first run, hence
# `force`.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [pkgs.jellyfin-mpv-shim];
    xdg.configFile."jellyfin-mpv-shim/mpv.conf" = {
      force = true;
      text = ''
        vo=gpu-next
        gpu-api=opengl
        gpu-context=wayland
        hwdec=nvdec
        target-colorspace-hint=yes
      '';
    };
  };
}
