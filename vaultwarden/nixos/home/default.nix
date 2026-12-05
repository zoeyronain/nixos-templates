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
    dig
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
      # Vaultwarden
      vwl = "journalctl -u vaultwarden -f";
      vwr = "sudo systemctl restart vaultwarden";
      vwh = "curl -s http://127.0.0.1:8000/alive";
      vwb = "sudo systemctl start backup-vaultwarden && sudo ls -la /var/backup/vaultwarden";
      # dynamic DNS
      ddl = "journalctl -u ddclient -f";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#vaultwarden";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
