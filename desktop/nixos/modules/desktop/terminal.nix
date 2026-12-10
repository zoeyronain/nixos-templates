{
  flake.modules.homeManager.desktop = {
    # Font comes from stylix (stylix.nix).
    programs.kitty = {
      enable = true;
      # Faster than kitty's defaults (5 and 1), which scroll too slowly.
      settings = {
        wheel_scroll_multiplier = 10;
        touch_scroll_multiplier = 3;
      };
    };
  };
}
