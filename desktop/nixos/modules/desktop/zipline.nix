# Region screenshot to the clipboard, from the old ~/zipline.sh.
# Bound to CTRL+SHIFT+S in hypr/hyprland.lua.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [
      (pkgs.writeShellApplication {
        name = "zipline-screenshot";
        runtimeInputs = with pkgs; [
          grimblast
          wl-clipboard
        ];
        text = ''
          export XDG_CURRENT_DESKTOP=sway

          #grimblast --freeze -save area - | wl-copy -t image/png

          #grim -g "$(slurp)" - | wl-copy

          grimblast --freeze save area /tmp/screenshot.png
          wl-copy < /tmp/screenshot.png
        '';
      })
    ];
  };
}
