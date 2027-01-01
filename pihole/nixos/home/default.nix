{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # Pi-hole
    phl = "journalctl -u pihole-ftl -f";
    phr = "sudo systemctl restart pihole-ftl";
    pht = "dig @127.0.0.1 example.com +short; dig @127.0.0.1 doubleclick.net +short";
    phg = "sudo -u pihole pihole -g"; # rebuild gravity (re-download lists)
    phpw = "sudo sed -n 's/^PIHOLE_PASSWORD=//p' /var/lib/secrets/pihole.env";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#pihole";
  };
}
