{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # harmonia
    hl = "journalctl -u harmonia -f";
    cached = "ls -l /nix/var/nix/profiles/cache/"; # pinned systems, one per host
  };
}
