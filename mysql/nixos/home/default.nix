{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # MySQL (Percona): root via auth_socket
    sql = "sudo mysql";
    sqll = "journalctl -u mysql -f";
    sqlr = "sudo systemctl restart mysql";
    sqlc = "sudo mysql -e 'select user, host, db, command, time from information_schema.processlist order by host'";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#mysql";
  };
}
