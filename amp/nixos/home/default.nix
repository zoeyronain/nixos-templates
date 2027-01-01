{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # AMP
    amps = "sudo -iu amp ampinstmgr status";
    ampsh = "sudo -iu amp";
    ampl = "journalctl -u ampinstmgr -u ampads-bootstrap -f";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#amp";
  };
}
