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
    sqlite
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
      # Uptime Kuma
      ukl = "journalctl -u uptime-kuma -f";
      ukr = "sudo systemctl restart uptime-kuma";
      ukh = "curl -s -o /dev/null -w '%{http_code}\\n' http://127.0.0.1:3001/";
      ukdb = "sudo sqlite3 /var/lib/private/uptime-kuma/kuma.db";
      # Beszel agent
      bzl = "journalctl -u beszel-agent -f";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#uptimekuma";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
