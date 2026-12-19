{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = with pkgs; [
      github-desktop
      bitwarden-desktop
      bitwarden-cli
      # GUI for gnome-keyring (change the Login keyring's password, inspect items).
      seahorse
    ];
  };
}
