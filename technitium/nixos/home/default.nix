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
      # Technitium DNS
      tdl = "journalctl -u technitium-dns-server -f";
      tdr = "sudo systemctl restart technitium-dns-server";
      tdt = "dig @127.0.0.1 example.com +short";
      tdpw = "sudo cat /var/lib/secrets/technitium-admin-password; echo";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#technitium";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
