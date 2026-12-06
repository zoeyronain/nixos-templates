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
      # Twingate Connector
      tgs = "systemctl status twingate-connector --no-pager";
      tgl = "journalctl -u twingate-connector -f";
      tgr = "sudo systemctl restart twingate-connector";
      tgv = "twingate-connector --version";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#twingate-connector";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
