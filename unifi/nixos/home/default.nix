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
    dig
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
      # UniFi
      ul = "journalctl -u unifi -f";
      ur = "sudo systemctl restart unifi";
      uh = "curl -sk https://127.0.0.1:8443/status";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
