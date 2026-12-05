# MySQL-compatible server for the Minecraft servers' plugins (LuckPerms, mcMMO, Plan,
# DiscordSRV, ...). Percona Server 9.7, a drop-in MySQL: CT 133 ran MySQL Community
# 9.7.4, and nixpkgs' plain `mysql` is only 8.4. The data came over as a logical dump.
#
# Clients connect over TCP 3306 from the LAN with their own accounts (password auth,
# caching_sha2_password). root@localhost uses auth_socket: `sudo mysql`.
#
# State:
#   /var/lib/mysql          data directory
#   /var/backup/mysql       nightly mysqldump of every database (03:30), <db>.gz
{
  config,
  lib,
  pkgs,
  site,
  ...
}:
let
  # Every database, empty ones included (the TrinityCore ones, fleet, rpgleveling), so
  # the nightly backup covers new data in them too.
  databases = [
    "auth"
    "characters"
    "discordSRV"
    "fleet"
    "hardcore"
    "hardcoresrv"
    "hotfixes"
    "hydiscordx"
    "imageframe"
    "luckperms"
    "mcmmo"
    "plan"
    "pronouns"
    "pronounsMC"
    "rpgleveling"
    "skinsrestorer"
    "tab"
    "world"
  ];
in
{
  services.mysql = {
    enable = true;
    package = pkgs.percona-server_9_7;
    settings.mysqld = {
      bind-address = "0.0.0.0";
      port = 3306;
      max_connections = 500; # as on CT 133
      character-set-server = "utf8mb4";
      collation-server = "utf8mb4_0900_ai_ci";
      # The X protocol (33060) is not used by any client.
      mysqlx = "OFF";
      # Binary logs only for point-in-time recovery between nightly dumps.
      binlog_expire_logs_seconds = 7 * 24 * 3600;
      skip-name-resolve = true;
    };
  };

  services.mysqlBackup = {
    enable = true;
    inherit databases;
    calendar = "03:30:00";
    singleTransaction = true;
  };

  # 3306 for the LAN only (modules/firewall.nix).
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [ 3306 ];
    }
  ];
}
