{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # Immich
    iml = "journalctl -u immich-server -f";
    imml = "journalctl -u immich-machine-learning -f";
    imr = "sudo systemctl restart immich-server immich-machine-learning";
    imh = "curl -s http://127.0.0.1:2283/api/server/ping; echo";
    imv = "curl -s http://127.0.0.1:2283/api/server/version; echo";
    impsql = "sudo -u immich psql immich";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#immich";
  };
}
