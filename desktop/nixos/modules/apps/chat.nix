# Chat apps from nixpkgs. Discord is Sunbird (sunbird.nix; vesktop.nix is the way back, off),
# The Lounge has its own file.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [
      pkgs.fluxer-bin
      pkgs.telegram-desktop
      pkgs.signal-desktop
    ];
  };
}
