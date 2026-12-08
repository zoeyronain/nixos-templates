{
  flake.modules.homeManager.desktop = {
    programs.kitty = {
      enable = true;
      font = {
        name = "JetBrainsMono Nerd Font";
        size = 11;
      };
    };
  };
}
