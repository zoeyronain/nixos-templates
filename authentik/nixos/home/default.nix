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
      # authentik (podman containers managed by NixOS: podman-authentik-*.service)
      aks = "sudo podman ps --format 'table {{.Names}}\t{{.Status}}\t{{.Image}}'";
      akl = "journalctl -u podman-authentik-server -f";
      akwl = "journalctl -u podman-authentik-worker -f";
      akldapl = "journalctl -u podman-authentik-ldap -f";
      akh = "curl -s -o /dev/null -w 'live %{http_code}\\n' http://127.0.0.1:9000/-/health/live/; curl -s -o /dev/null -w 'ready %{http_code}\\n' http://127.0.0.1:9000/-/health/ready/";
      akshell = "sudo podman exec -it authentik-worker ak shell";
      akrestart = "sudo systemctl restart podman-authentik-server podman-authentik-worker podman-authentik-ldap";
      akdb = "sudo -u postgres psql authentik";
      # dynamic DNS
      ddl = "journalctl -u ddclient -f";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#authentik";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
