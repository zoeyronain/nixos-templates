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
      # Nextcloud (nextcloud-occ is the module's wrapper, runs as the nextcloud user)
      occ = "sudo nextcloud-occ";
      ncs = "sudo nextcloud-occ status";
      ncl = "sudo tail -f /var/lib/nextcloud/data/nextcloud.log";
      ncm-on = "sudo nextcloud-occ maintenance:mode --on";
      ncm-off = "sudo nextcloud-occ maintenance:mode --off";
      ncsetup = "sudo systemctl restart nextcloud-setup && journalctl -u nextcloud-setup -n 30 --no-pager";
      # Collabora
      cooll = "journalctl -u coolwsd -f";
      coolh = "curl -s http://127.0.0.1:9980/hosting/discovery | head -c 200";
      # dynamic DNS
      ddl = "journalctl -u ddclient -f";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#nextcloud";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
