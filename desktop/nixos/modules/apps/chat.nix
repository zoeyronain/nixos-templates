{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = with pkgs; [
      vesktop
      telegram-desktop
    ];
  };
}
