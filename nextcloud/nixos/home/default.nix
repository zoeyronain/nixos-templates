{pkgs, ...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    dig
  ];

  programs.zsh.shellAliases = {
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
  };
}
