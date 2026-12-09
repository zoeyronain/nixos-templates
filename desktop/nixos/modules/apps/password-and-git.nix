{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = with pkgs; [
      github-desktop
      bitwarden-desktop
      bitwarden-cli
    ];
  };
}
