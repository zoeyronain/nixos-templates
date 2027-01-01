{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # Twingate Connector
    tgs = "systemctl status twingate-connector --no-pager";
    tgl = "journalctl -u twingate-connector -f";
    tgr = "sudo systemctl restart twingate-connector";
    tgv = "twingate-connector --version";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#twingate-connector";
  };
}
