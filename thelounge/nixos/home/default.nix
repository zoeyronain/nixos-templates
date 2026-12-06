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
      # The Lounge
      tll = "journalctl -u thelounge -f";
      tlr = "sudo systemctl restart thelounge";
      tlu = "sudo -u thelounge thelounge list"; # users; add: sudo -u thelounge thelounge add <name>
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#thelounge";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
