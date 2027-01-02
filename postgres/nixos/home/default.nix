{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    sql = "sudo -u postgres psql";
    sqlc = "sudo -u postgres psql -c 'select usename, datname, client_addr, state from pg_stat_activity where client_addr is not null order by 1, 3'";
    sqll = "journalctl -u postgresql -f";
    sqlr = "sudo systemctl restart postgresql";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#postgres";
  };
}
