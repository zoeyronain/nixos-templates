{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [pkgs.nextcloud-client];
  };
}
