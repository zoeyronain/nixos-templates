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
      # BookOrbit
      bol = "journalctl -u bookorbit -f";
      bor = "sudo systemctl restart bookorbit";
      boh = "curl -s -o /dev/null -w '%{http_code}\\n' http://127.0.0.1:3000/";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#bookorbit";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
