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
      # Pi-hole
      phl = "journalctl -u pihole-ftl -f";
      phr = "sudo systemctl restart pihole-ftl";
      pht = "dig @127.0.0.1 example.com +short; dig @127.0.0.1 doubleclick.net +short";
      phg = "sudo -u pihole pihole -g"; # rebuild gravity (re-download lists)
      phpw = "sudo sed -n 's/^PIHOLE_PASSWORD=//p' /var/lib/secrets/pihole.env";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#pihole";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
