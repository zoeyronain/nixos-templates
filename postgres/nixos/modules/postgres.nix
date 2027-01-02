# One PostgreSQL 18 server for several apps, each with its own database and account of the
# same name. Made to be copied live to the standby server (CloudNativePG, also 18): both
# sides must stay on the same major version, so bump them together.
#
# Apps connect with a password, each only from the host named in `databases`. TLS is required
# except where an app cannot do it (`tls = false`).
#
# Secrets: /var/lib/secrets/<name>.password   made by ../scripts/app-passwords.sh. An account
# without one cannot log in.
#
# State:
#   /var/lib/postgresql/18        data directory
#   /var/lib/postgresql/tls       certificate and the small authority that signed it (ca.crt),
#                                 made on the first start; clients that check it need ca.crt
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
    fluxer.host = site.ip.fluxer;
    # Its Rust parts are built without TLS. Both machines are guests of the same Proxmox host,
    # so the traffic never leaves it, and the password itself is not sent in the clear.
    pluralkit = {
      host = site.ip.fluxer;
      tls = false;
    };
  };
  hosts = lib.unique (lib.mapAttrsToList (_: db: db.host) databases);
  withPassword = lib.filter (name: builtins.pathExists (../secrets + "/${name}.password")) names;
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
      lib.mapAttrsToList (
        name: db: "${
          if db.tls or true
          then "hostssl"
          else "host"
        } ${name} ${name} ${db.host}/32 scram-sha-256\n"
      )
      databases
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
    description = "Certificate for PostgreSQL";
    requiredBy = ["postgresql.service"];
    before = ["postgresql.service"];
    unitConfig.ConditionPathExists = "!${tls}/ca.crt";
    path = [pkgs.openssl];
    serviceConfig = {
      Type = "oneshot";
      User = "postgres";
      Group = "postgres";
      StateDirectory = "postgresql postgresql/tls";
      StateDirectoryMode = "0750";
      UMask = "0077";
    };
    # A server certificate must not be its own authority: Fluxer refuses that. The authority's
    # key is thrown away. ca.crt is moved in last, so a broken first try is repeated.
    script = ''
      cd ${tls}
      new() { openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 7300 "$@"; }
      new -subj "/CN=${config.networking.hostName} authority" -keyout ca.key -out new-ca.crt
      new -subj "/CN=${config.networking.hostName}" \
        -addext "basicConstraints=critical,CA:FALSE" \
        -addext "subjectAltName=DNS:${config.networking.hostName},IP:${site.ip.postgres}" \
        -CA new-ca.crt -CAkey ca.key -keyout server.key -out server.crt
      rm ca.key
      mv new-ca.crt ca.crt
    '';
  };

  # Fluxer's database uses an add-on that only an administrator can create.
  systemd.services.postgresql-setup.postStart = ''
    psql -X -q -d fluxer -c 'create extension if not exists pg_stat_statements'
  '';

  gitops.restartUnits = lib.genAttrs (map (name: "${name}.password") withPassword) (_: ["postgresql-passwords.service"]);
  systemd.services.postgresql-passwords = lib.mkIf (withPassword != []) {
    description = "Passwords of the apps' PostgreSQL accounts";
    wantedBy = ["multi-user.target"];
    after = ["postgresql.target"];
    requires = ["postgresql.target"];
    path = [config.services.postgresql.package];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      User = "postgres";
      LoadCredential = map (name: "${name}:/var/lib/secrets/${name}.password") withPassword;
    };
    # psql reads the files itself, so no password is in a command line.
    script =
      lib.concatMapStrings (name: ''
        psql -X -q -v ON_ERROR_STOP=1 -d postgres <<'SQL'
        \set pw `cat "$CREDENTIALS_DIRECTORY/${name}"`
        alter role ${name} password :'pw';
        SQL
      '')
      withPassword;
  };

  services.postgresqlBackup = {
    enable = true;
    databases = names;
    location = "/var/backup/postgresql";
    compression = "gzip";
    startAt = "*-*-* 03:10:00";
  };

  firewall.allowFrom =
    map (source: {
      inherit source;
      tcp = [config.services.postgresql.settings.port];
    })
    hosts;
}
