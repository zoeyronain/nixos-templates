{pkgs, ...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    sqlite
  ];

  programs.zsh.shellAliases = {
    # Uptime Kuma
    ukl = "journalctl -u uptime-kuma -f";
    ukr = "sudo systemctl restart uptime-kuma";
    ukh = "curl -s -o /dev/null -w '%{http_code}\\n' http://127.0.0.1:3001/";
    ukdb = "sudo sqlite3 /var/lib/private/uptime-kuma/kuma.db";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#uptimekuma";
  };
}
