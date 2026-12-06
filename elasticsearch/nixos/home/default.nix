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
      # Elasticsearch: `es <path> [curl args]` as the admin user, e.g. `es _cat/indices?v`
      es = "f() { curl -s -u \"admin:$(sudo cat /var/lib/secrets/elasticsearch-admin)\" \"http://127.0.0.1:9200/$1\" \"\${@:2}\"; echo; }; f";
      esl = "journalctl -u elasticsearch -f";
      esr = "sudo systemctl restart elasticsearch";
      esh = "es '_cluster/health?pretty'";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#elasticsearch";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
