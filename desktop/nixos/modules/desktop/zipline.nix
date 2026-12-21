# Region screenshot to the clipboard, from the old ~/zipline.sh.
# Bound to CTRL+SHIFT+S in hypr/hyprland.lua and umbriel/config.toml.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [
      (pkgs.writeShellApplication {
        name = "zipline-screenshot";
        runtimeInputs = with pkgs; [
          grim
          grimblast
          slurp
          wl-clipboard
        ];
        # grimblast's area mode asks hyprctl for the windows, so it only works in
        # Hyprland; other sessions (Umbriel) pick the area with slurp and grab it
        # with grim. Esc in either picker exits non-zero and stops the script.
        text = ''
          if [ -n "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
            XDG_CURRENT_DESKTOP=sway grimblast --freeze save area /tmp/screenshot.png
          else
            area=$(slurp)
            grim -g "$area" /tmp/screenshot.png
          fi
          wl-copy < /tmp/screenshot.png
        '';
      })
    ];
  };
}
