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
      # MySQL (Percona): root via auth_socket
      sql = "sudo mysql";
      sqll = "journalctl -u mysql -f";
      sqlr = "sudo systemctl restart mysql";
      sqlc = "sudo mysql -e 'select user, host, db, command, time from information_schema.processlist order by host'";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#mysql";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
