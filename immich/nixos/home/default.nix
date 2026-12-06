{
  pkgs,
  username,
  ...
}: {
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
      # Immich
      iml = "journalctl -u immich-server -f";
      imml = "journalctl -u immich-machine-learning -f";
      imr = "sudo systemctl restart immich-server immich-machine-learning";
      imh = "curl -s http://127.0.0.1:2283/api/server/ping; echo";
      imv = "curl -s http://127.0.0.1:2283/api/server/version; echo";
      impsql = "sudo -u immich psql immich";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#immich";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
