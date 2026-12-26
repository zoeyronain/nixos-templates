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
# `vodka` starts the launcher from ~/.local/share/vodka/launcher (VODKA_DIR overrides;
# VODKA keeps its data and Proton prefix next to it in ~/.local/share/vodka). The app
# menu entry "VODKA" runs the same command. On this NVIDIA machine its WebKitGTK window
# only draws with GDK_BACKEND=x11 and WEBKIT_DISABLE_DMABUF_RENDERER=1 (under Wayland it
# is blank or squeezed into a thin column).
#
# GTK aborts ("No GSettings schemas are installed") when it opens a file dialog unless
# gtk3's and gsettings-desktop-schemas' schemas are on XDG_DATA_DIRS. Nix packages get
# them from their wrapper; prebuilt programs run through nix-ld (VODKA, NXPress) do not,
# so they are set for the whole session.
{
  flake.modules.nixos.gaming = {
    lib,
    pkgs,
    ...
  }: let
    vodka = pkgs.writeShellScriptBin "vodka" ''
      cd "''${VODKA_DIR:-$HOME/.local/share/vodka/launcher}" || exit 1
      export GDK_BACKEND=x11 WEBKIT_DISABLE_DMABUF_RENDERER=1
      exec ./vodka-launcher "$@"
    '';
    # App menu entry for `vodka`, with the launcher's own icon (from the source repo).
    icon = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/skuza-oss/vodka/6919f8fcb9783d8d99671765450b285d9ab471d5/launcher/src-tauri/icons/icon.png";
      hash = "sha256-J3+ZNryxJQPZFwKmbb5y61kgjLR4NAGwSqKitZpm49o=";
    };
    vodkaIcon = pkgs.runCommand "vodka-icon" {} ''
      install -Dm644 ${icon} $out/share/icons/hicolor/256x256/apps/vodka.png
    '';
    vodkaDesktop = pkgs.makeDesktopItem {
      name = "vodka";
      desktopName = "VODKA";
      genericName = "Game Launcher";
      exec = "vodka";
      icon = "vodka";
      categories = ["Game"];
      startupWMClass = "Vodka-launcher"; # X11 window (GDK_BACKEND=x11)
    };
  in {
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

    environment.sessionVariables.XDG_DATA_DIRS = lib.mkAfter (
      map (p: "${p}/share/gsettings-schemas/${p.name}") [pkgs.gtk3 pkgs.gsettings-desktop-schemas]
    );

    environment.systemPackages = with pkgs; [
      umu-launcher
      cabextract
      vodka
      vodkaIcon
      vodkaDesktop
    ];

    systemd.tmpfiles.rules = [
      "L+ /bin/bash - - - - /run/current-system/sw/bin/bash"
      "L+ /usr/bin/realpath - - - - /run/current-system/sw/bin/realpath"
      "L+ /usr/bin/nvidia-smi - - - - /run/current-system/sw/bin/nvidia-smi"
      "L+ /usr/bin/xdg-open - - - - /run/current-system/sw/bin/xdg-open"
    ];
  };
}
