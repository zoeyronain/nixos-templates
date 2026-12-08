# Hyprland compositor. Configured in Lua (0.55+); HM's hyprland module only
# writes the deprecated hyprland.conf, so ./hypr is linked as-is.
# ~/.config/hypr/noctalia.lua stays writable: Noctalia generates it.
{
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
      nemo
      gnome-calculator
      btop
      xhost
    ];
  };

  flake.modules.homeManager.desktop = {
    xdg.configFile."hypr/hyprland.lua".source = ./hypr/hyprland.lua;
    xdg.configFile."hypr/config" = {
      source = ./hypr/config;
      recursive = true;
    };
  };
}
