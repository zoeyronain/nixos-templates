# Hyprland compositor. Configured in Lua (0.55+); HM's hyprland module only
# writes the deprecated hyprland.conf, so the folder is linked as-is. The Lua
# files live in the private site repo (site.paths.desktop_hypr), not here.
# ~/.config/hypr/noctalia.lua stays writable: Noctalia generates it.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
  hyprDir = "${inputs.site}/${site.paths.desktop_hypr}";
in {
  flake.modules.nixos.desktop = {pkgs, ...}: {
    programs.hyprland = {
      enable = true;
      xwayland.enable = true;
    };

    xdg.portal = {
      enable = true;
      extraPortals = [pkgs.xdg-desktop-portal-gtk];
    };
    security.polkit.enable = true;
    services.gnome.gnome-keyring.enable = true;
    programs.dconf.enable = true;

    # Electron/Chromium apps run as native Wayland clients.
    environment.sessionVariables.NIXOS_OZONE_WL = "1";

    # Used by binds, autostart and window rules in ./hypr
    environment.systemPackages = with pkgs; [
      wl-clipboard
      grim
      slurp
      playerctl
      brightnessctl
      hyprpicker
      gnome-calculator
      btop
      xhost
    ];
  };

  flake.modules.homeManager.desktop = {lib, ...}: {
    # The Noctalia "Hyprland Settings" plugin writes this file itself, so it has to be a
    # real, writable file (not a store link). hyprland.lua already requires it. Created
    # empty once; never overwritten. After linkGeneration and with mkdir -p: on a fresh
    # install ~/.config/hypr does not exist yet, and the activation (and so the whole
    # home-manager service) failed on the touch.
    home.activation.hyprlandSettingsFile = lib.hm.dag.entryAfter ["linkGeneration"] ''
      mkdir -p "$HOME/.config/hypr"
      touch "$HOME/.config/hypr/hyprland-settings.lua"
    '';

    # Screen sharing: apps may reuse an earlier "share this" choice without asking again.
    xdg.configFile."hypr/xdph.conf".text = ''
      screencopy {
          allow_token_by_default = true
      }
    '';

    xdg.configFile."hypr/hyprland.lua".source = "${hyprDir}/hyprland.lua";
    xdg.configFile."hypr/config" = {
      source = "${hyprDir}/config";
      recursive = true;
    };
  };
}
