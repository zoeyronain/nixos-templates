# The shim opens its own mpv window, so mpv can pass HDR through to the compositor:
# gpu-next with `target-colorspace-hint` sends the video's colour space (PQ/BT.2020) to
# Hyprland, which switches the monitor to HDR (the monitor needs `cm = hdr`). It has to
# be the OpenGL/Wayland context: on the Vulkan one (waylandvk) NVIDIA loses the surface
# (VK_ERROR_SURFACE_LOST_KHR) when the shim's already-open window switches to the HDR
# swapchain, and nothing plays. `hwdec` here pins NVDEC (the shim's own default is off).
# Trial: the hint is off because the monitor flickered while the NVIDIA driver re-sent the
# HDR infoframe during playback (kernel log: "Infoframe changed on CRTC"). HDR video then
# is not signalled to the monitor; set it back to `yes` to restore passthrough.
# `nvdec-copy` instead of `nvdec`: after seeking, the zero-copy NVDEC to OpenGL path showed
# corrupt, flickering frames; the copy variant still decodes on the GPU.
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
        hwdec=nvdec-copy
        target-colorspace-hint=no
      '';
    };
  };
}
