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
      # Forgejo
      fjl = "journalctl -u forgejo -f";
      fjr = "sudo systemctl restart forgejo";
      fjh = "curl -s http://127.0.0.1:3000/api/healthz";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#forgejo";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
