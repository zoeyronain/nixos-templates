# Nextcloud 35 (replaces the Ubuntu VM 119 "nextcloud.<lab-domain>" at <nextcloud-old-ip>).
#
# Layout (NixOS module defaults):
#   /var/lib/nextcloud/config/config.php   the old instance's config.php (instanceid,
#                                          passwordsalt, secret, mail settings, ...).
#                                          The module adds override.config.php on top.
#   /var/lib/nextcloud/data                the old /var/www/nextcloud-data
#   MariaDB 11.8 (local, unix socket)      database `nextcloud`, user `nextcloud`
#                                          (table prefix oc_ comes from config.php)
#   Redis (valkey) socket                  distributed cache + file locking
#
# Served over plain HTTP on :80 by the module's nginx. TLS terminates on the
# edge proxy (edge/nixos/nginx/conf.d/nextcloud.<lab-domain>.conf).
#
# Apps come from nixpkgs (nextcloud35Packages.apps) plus the three full-text
# search apps from their app-store release tarballs; the app store is off.
# files_antivirus/ClamAV was dropped on purpose.
{
  config,
  lib,
  pkgs,
  site,
  ...
}: {
  services.nextcloud = {
    enable = true;
    package = pkgs.nextcloud35;
    phpPackage = pkgs.php85; # same PHP as the old VM
    hostName = "nextcloud.${site.domain.lab}";

    database.createLocally = true;
    config = {
      dbtype = "mysql";
      dbname = "nextcloud";
      dbuser = "nextcloud";
    };

    configureRedis = true;
    caching.apcu = true;
    maxUploadSize = "16G";

    extraApps = {
      inherit
        (config.services.nextcloud.package.packages.apps)
        oidc
        oidc_login
        richdocuments
        sociallogin
        twofactor_webauthn
        user_oidc
        user_saml
        ;

      # Full-text search, not packaged in nixpkgs, so taken from the app store
      # releases. Index: Elasticsearch 9.5 on CT 819 (<elasticsearch-ip>:9200, ../../elasticsearch), user
      # `nextcloud` (password in /var/lib/secrets/elasticsearch-nextcloud, set into
      # the app config by occ, see README). Text extraction is done by
      # Elasticsearch's ingest-attachment plugin.
      fulltextsearch = pkgs.fetchNextcloudApp {
        url = "https://github.com/nextcloud-releases/fulltextsearch/releases/download/v35.0.1/fulltextsearch-v35.0.1.tar.gz";
        hash = "sha256-a0mPLY6STE8kgcOdKOPA6CbG865SZEGj1rVS/iOku2w=";
        license = "agpl3Plus";
      };
      fulltextsearch_elasticsearch = pkgs.fetchNextcloudApp {
        url = "https://github.com/nextcloud-releases/fulltextsearch_elasticsearch/releases/download/v35.0.1/fulltextsearch_elasticsearch-v35.0.1.tar.gz";
        hash = "sha256-nomFjyIO8xlBGm7UHrpWgRm5813SajlqzMRQNlVMQEI=";
        license = "agpl3Plus";
      };
      files_fulltextsearch = pkgs.fetchNextcloudApp {
        url = "https://github.com/nextcloud-releases/files_fulltextsearch/releases/download/v35.0.1/files_fulltextsearch-v35.0.1.tar.gz";
        hash = "sha256-ybnQK/hhIHn3B3qC+ifqZMwIrBVuOSgfumvD4uUSDa8=";
        license = "agpl3Plus";
      };
    };
    extraAppsEnable = true;

    settings = {
      datadirectory = "/var/lib/nextcloud/data";
      # TLS terminates on edge; don't use `https = true`, which adds a second
      # HSTS header next to the one edge already sends.
      overwriteprotocol = "https";
      "overwrite.cli.url" = "https://nextcloud.${site.domain.lab}/";
      # Only the edge proxy. Trusting the whole LAN (the old config had
      # <lan-cidr>) makes LAN clients look like proxies, so Nextcloud
      # logs and rate-limits them as the edge's IP.
      trusted_proxies = [site.ip.edge] ++ lib.optional (site.ip ? edge-next) site.ip.edge-next; # edge (CT 802), and a second one during a move
      default_phone_region = "US";
      maintenance_window_start = 1;
      log_type = "file";
    };

    phpOptions = {
      "opcache.interned_strings_buffer" = "32";
      "opcache.memory_consumption" = "256";
    };
  };

  services.mysql.package = pkgs.mariadb_118; # the dump comes from MariaDB 11.8
  # Nextcloud's recommended MariaDB settings (admin manual, "Database configuration").
  services.mysql.settings.mysqld = {
    transaction_isolation = "READ-COMMITTED";
    binlog_format = "ROW";
    innodb_buffer_pool_size = "1G";
    max_allowed_packet = "64M";
    # serverinfo's database advisor: warning below 128M; hints for the slow log.
    innodb_log_file_size = "256M";
    slow_query_log = 1;
    long_query_time = 2;
  };
  services.redis.package = pkgs.valkey;

  networking.firewall.allowedTCPPorts = [80];
}
