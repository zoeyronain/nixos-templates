{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # Elasticsearch: `es <path> [curl args]` as the admin user, e.g. `es _cat/indices?v`
    es = "f() { curl -s -u \"admin:$(sudo cat /var/lib/secrets/elasticsearch-admin)\" \"http://127.0.0.1:9200/$1\" \"\${@:2}\"; echo; }; f";
    esl = "journalctl -u elasticsearch -f";
    esr = "sudo systemctl restart elasticsearch";
    esh = "es '_cluster/health?pretty'";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#elasticsearch";
  };
}
