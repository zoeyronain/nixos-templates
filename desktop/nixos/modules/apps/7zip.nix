{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [pkgs._7zz];
  };
}
