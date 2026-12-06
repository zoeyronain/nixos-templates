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
      # BookStack
      bsl = "journalctl -u phpfpm-bookstack -u bookstack-setup -u nginx -f";
      bsr = "sudo systemctl restart phpfpm-bookstack";
      bsh = "curl -s -o /dev/null -w '%{http_code}\\n' http://127.0.0.1/login";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#bookstack";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
