{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # Fluxer + bots (rootless Docker as user apps)
    fx = "appc fluxer"; # fx ps, fx logs -f
    fxd = "appc fluxer exec fluxer fluxerd"; # fxd ps, fxd health, fxd logs api
    ad = "appsdocker"; # ad ps -a
    units = "sudo systemctl --user -M apps@ list-units 'compose-*' docker.service";
    bk = "sudo systemctl start apps-backup && journalctl -u apps-backup -n 40";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#fluxer";
  };
}
