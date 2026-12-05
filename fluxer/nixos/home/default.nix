{ pkgs, username, ... }:
{
  home.username = username;
  home.homeDirectory = "/home/${username}";
  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    htop
    ripgrep
    fd
    ncdu
  ];

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    history = {
      size = 50000;
      ignoreDups = true;
      share = true;
    };
    shellAliases = {
      # Fluxer + bots (rootless Docker as user apps)
      fx = "appc fluxer";                       # fx ps, fx logs -f
      fxd = "appc fluxer exec fluxer fluxerd";  # fxd ps, fxd health, fxd logs api
      ad = "appsdocker";                        # ad ps -a
      units = "sudo systemctl --user -M apps@ list-units 'compose-*' docker.service";
      bk = "sudo systemctl start apps-backup && journalctl -u apps-backup -n 40";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#fluxer";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
