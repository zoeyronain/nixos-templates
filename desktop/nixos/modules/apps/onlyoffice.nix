{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [pkgs.onlyoffice-desktopeditors];
  };
}
