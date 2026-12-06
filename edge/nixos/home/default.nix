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
    jq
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
      # nginx (runs from /etc/nginx/nginx.conf because enableReload = true)
      ngt = "sudo nginx -t -c /etc/nginx/nginx.conf";
      ngr = "sudo systemctl reload nginx";
      ngl = "journalctl -u nginx -f";
      # Bluesky PDS
      pdsl = "journalctl -u bluesky-pds -f";
      pdsr = "sudo systemctl restart bluesky-pds";
      pdsh = "curl -s http://127.0.0.1:3002/xrpc/_health";
      # certificates
      certs = "sudo certbot certificates";
      renew-dry = "sudo certbot renew --dry-run --dns-cloudflare-propagation-seconds 60";
      # dynamic DNS
      ddl = "journalctl -u ddclient -f";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#edge";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
