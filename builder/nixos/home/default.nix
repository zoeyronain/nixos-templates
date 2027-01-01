{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # the build timers (user units of the builder user)
    hl = "journalctl _SYSTEMD_USER_UNIT=cache-build.service -f";
    hf = "journalctl _SYSTEMD_USER_UNIT=flake-update.service -f";
  };
}
