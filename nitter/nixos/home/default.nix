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
      # Nitter
      nitl = "journalctl -u nitter -f";
      nitr = "sudo systemctl restart nitter";
      nith = "curl -s -o /dev/null -w '%{http_code}\\n' http://127.0.0.1:8080/jack";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#nitter";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
