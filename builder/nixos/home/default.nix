{
  pkgs,
  username,
  ...
}: {
  home.username = username;
  home.homeDirectory = "/home/${username}";
  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    htop
    ripgrep
    fd
    ncdu
  ];

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    history = {
      size = 50000;
      ignoreDups = true;
      share = true;
    };
    shellAliases = {
      # the build timers (user units of the builder user)
      hl = "journalctl _SYSTEMD_USER_UNIT=cache-build.service -f";
      hf = "journalctl _SYSTEMD_USER_UNIT=flake-update.service -f";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
