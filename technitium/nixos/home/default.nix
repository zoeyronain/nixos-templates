{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # Technitium DNS
    tdl = "journalctl -u technitium-dns-server -f";
    tdr = "sudo systemctl restart technitium-dns-server";
    tdt = "dig @127.0.0.1 example.com +short";
    tdpw = "sudo cat /var/lib/secrets/technitium-admin-password; echo";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#technitium";
  };
}
