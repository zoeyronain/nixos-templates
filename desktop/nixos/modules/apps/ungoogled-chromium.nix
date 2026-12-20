{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [pkgs.ungoogled-chromium];
  };
}
