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
      # AMP
      amps = "sudo -iu amp ampinstmgr status";
      ampsh = "sudo -iu amp";
      ampl = "journalctl -u ampinstmgr -u ampads-bootstrap -f";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#amp";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
