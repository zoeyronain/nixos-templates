{ pkgs, username, site, ... }:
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
      # Prometheus
      proml = "journalctl -u prometheus -f";
      promr = "sudo systemctl restart prometheus";
      promt = "curl -s http://127.0.0.1:9090/api/v1/targets | jq -r '.data.activeTargets[] | \"\\(.labels.job)\\t\\(.health)\\t\\(.lastError)\"'";
      # Proxmox VE exporter
      pvel = "journalctl -u prometheus-pve-exporter -f";
      pveh = "curl -s 'http://127.0.0.1:9221/pve?target=${site.ip.pve}' | head";
      # Grafana
      grafl = "journalctl -u grafana -f";
      grafr = "sudo systemctl restart grafana";
      grafh = "curl -s http://127.0.0.1:3000/api/health";
      # dynamic DNS
      ddl = "journalctl -u ddclient -f";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#monitoring";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
