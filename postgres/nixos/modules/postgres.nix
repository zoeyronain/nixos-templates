# One PostgreSQL 18 server for several apps, each with its own database and account of the
# same name. Made to be copied live to the standby server (CloudNativePG, also 18): both
# sides must stay on the same major version, so bump them together.
#
# Apps connect over TLS with a password, each only from the host named in `databases`.
# An account has no password at first and cannot log in until one is set:
#   sudo -u postgres psql -c '\password <name>'
#
# State:
#   /var/lib/postgresql/18        data directory
#   /var/lib/postgresql/tls       self-signed certificate, made on the first start
#   /var/backup/postgresql        nightly dump of every database (03:10), <db>.sql.gz
{
  config,
  lib,
  pkgs,
  site,
  ...
}: let
  # Database and account name -> the host that may use it.
  databases = {
    fluxer = site.ip.fluxer;
    pluralkit = site.ip.fluxer;
  };
  names = lib.attrNames databases;
  tls = "/var/lib/postgresql/tls";
in {
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_18;
    enableTCPIP = true;
    # PostgreSQL's own sort order instead of the C library's: the standby runs another
    # C library, and a live copy would have broken indexes where the two sort differently.
    initdbArgs = [
      "--encoding=UTF8"
      "--locale=C"
      "--locale-provider=builtin"
      "--builtin-locale=C.UTF-8"
    ];
    ensureDatabases = names;
    ensureUsers =
      map (name: {
        inherit name;
        ensureDBOwnership = true;
      })
      names;
    authentication = lib.concatStrings (
      lib.mapAttrsToList (name: host: "hostssl ${name} ${name} ${host}/32 scram-sha-256\n") databases
    );
    settings = {
      ssl = true;
      ssl_cert_file = "${tls}/server.crt";
      ssl_key_file = "${tls}/server.key";
      # A live copy needs at least as many on its side.
      max_connections = 200;
      shared_buffers = "512MB";
      effective_cache_size = "1GB";
      shared_preload_libraries = "pg_stat_statements";
      wal_compression = "zstd";
      # Changes kept for a copy that is offline. Beyond this the copy has to be made anew,
      # instead of the disk here filling up.
      max_slot_wal_keep_size = "8GB";
    };
  };

  systemd.services.postgresql-tls = {
    description = "Self-signed certificate for PostgreSQL";
    requiredBy = ["postgresql.service"];
    before = ["postgresql.service"];
    unitConfig.ConditionPathExists = "!${tls}/server.crt";
    path = [pkgs.openssl];
    serviceConfig = {
      Type = "oneshot";
      User = "postgres";
      Group = "postgres";
      StateDirectory = "postgresql postgresql/tls";
      StateDirectoryMode = "0750";
      UMask = "0077";
    };
    # The certificate is moved in last, so a broken first try is repeated.
    script = ''
      cd ${tls}
      openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 7300 \
        -subj "/CN=${config.networking.hostName}" \
        -addext "subjectAltName=DNS:${config.networking.hostName},IP:${site.ip.postgres}" \
        -keyout server.key -out new.crt
      mv new.crt server.crt
    '';
  };

  services.postgresqlBackup = {
    enable = true;
    databases = names;
    location = "/var/backup/postgresql";
    compression = "gzip";
    startAt = "*-*-* 03:10:00";
  };

  firewall.allowFrom = map (source: {
    inherit source;
    tcp = [config.services.postgresql.settings.port];
  }) (lib.unique (lib.attrValues databases));
}
