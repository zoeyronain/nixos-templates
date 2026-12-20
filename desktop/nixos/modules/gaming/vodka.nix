# Packages the VODKA Linux launcher needs (github.com/skuza-oss/vodka, linux/README.md).
# The downloaded launcher is a prebuilt binary, so nix-ld provides the loader and the
# GTK 3 / WebKitGTK 4.1 libraries it links against. umu-launcher and cabextract are
# called by its scripts; GE-Proton comes from the Steam module (set PROTONPATH, or
# pick it under System > Runner paths). bash, curl, coreutils, grep, vulkaninfo and
# xdg-open are already on the system.
#
# The launcher also runs a few tools by absolute path (/bin/bash, /usr/bin/realpath,
# /usr/bin/nvidia-smi, /usr/bin/xdg-open), which NixOS does not have: without them it
# fails with "No such file or directory (os error 2)". The links below point them at
# the system's own tools.
#
# On this NVIDIA machine its WebKitGTK window only draws with
#   GDK_BACKEND=x11 WEBKIT_DISABLE_DMABUF_RENDERER=1 ./vodka-launcher
# (under Wayland it comes up blank or squeezed into a thin column).
{
  flake.modules.nixos.gaming = {pkgs, ...}: {
    programs.nix-ld.enable = true;
    programs.nix-ld.libraries = with pkgs; [
      gtk3
      webkitgtk_4_1
      libsoup_3
      glib
      glib-networking
      cairo
      pango
      gdk-pixbuf
      atk
      openssl
      libxkbcommon
      wayland
      libx11
      libxcursor
      libxi
      libxrandr
      vulkan-loader
      libGL
      dbus
    ];

    environment.systemPackages = with pkgs; [
      umu-launcher
      cabextract
    ];

    systemd.tmpfiles.rules = [
      "L+ /bin/bash - - - - /run/current-system/sw/bin/bash"
      "L+ /usr/bin/realpath - - - - /run/current-system/sw/bin/realpath"
      "L+ /usr/bin/nvidia-smi - - - - /run/current-system/sw/bin/nvidia-smi"
      "L+ /usr/bin/xdg-open - - - - /run/current-system/sw/bin/xdg-open"
    ];
  };
}
