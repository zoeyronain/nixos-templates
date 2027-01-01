{pkgs, ...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    dig
  ];

  programs.zsh.shellAliases = {
    # Vaultwarden
    vwl = "journalctl -u vaultwarden -f";
    vwr = "sudo systemctl restart vaultwarden";
    vwh = "curl -s http://127.0.0.1:8000/alive";
    vwb = "sudo systemctl start backup-vaultwarden && sudo ls -la /var/backup/vaultwarden";
  };
}
