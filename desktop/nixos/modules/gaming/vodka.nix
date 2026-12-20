# Packages the VODKA Linux launcher needs (github.com/skuza-oss/vodka, linux/README.md).
# The downloaded launcher is a prebuilt binary, so nix-ld provides the loader and the
# GTK 3 / WebKitGTK 4.1 libraries it links against. umu-launcher and cabextract are
# called by its scripts; GE-Proton comes from the Steam module (set PROTONPATH, or
# pick it under System > Runner paths). bash, curl, coreutils, grep, vulkaninfo and
# xdg-open are already on the system.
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
  };
}
