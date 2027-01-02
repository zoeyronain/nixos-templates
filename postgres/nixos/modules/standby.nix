# Live copy on the standby server: a read-only PostgreSQL there follows this one.
#
# This machine dials a WireGuard link to the server, so no port is open at home. Through the
# link the server reaches PostgreSQL here and nothing else, with the account `standby`,
# which may copy the whole server but is not an administrator.
#
# Secrets (../scripts/standby-link.sh makes them; without them all of this is off):
#   /var/lib/secrets/standby-link.key         private key of the link
#   /var/lib/secrets/standby-copy.password    password of the account `standby`
#
# The copy's side: talos-nixidy, modules/apps/postgres-home.nix.
{
  config,
  lib,
  site,
  ...
}: let
  inherit (site.standby) link;
  key = "/var/lib/secrets/standby-link.key";
  password = "/var/lib/secrets/standby-copy.password";
in
  lib.mkIf (builtins.pathExists ../secrets/standby-link.key) {
    networking.wireguard.interfaces.wg-standby = {
      ips = ["${link.postgres}/32"];
      privateKeyFile = key;
      peers = [
        {
          inherit (link) publicKey;
          endpoint = "${site.standby.address}:${toString link.port}";
          allowedIPs = ["${link.server}/32"];
          persistentKeepalive = 25; # keeps the way in open through the router
        }
      ];
    };

    firewall.allowFrom = [
      {
        source = link.server;
        tcp = [config.services.postgresql.settings.port];
      }
    ];

    services.postgresql = {
      ensureUsers = [
        {
          name = "standby";
          ensureClauses = {
            login = true;
            replication = true;
          };
        }
      ];
      authentication = ''
        hostssl replication standby ${link.server}/32 scram-sha-256
        hostssl postgres standby ${link.server}/32 scram-sha-256
      '';
      # Changes kept for a copy that was away (server or line down). After more than this
      # the copy has to be made anew.
      settings.wal_keep_size = "8GB";
    };

    gitops.restartUnits."standby-copy.password" = ["postgresql-standby-password.service"];
    systemd.services.postgresql-standby-password = {
      description = "Password of the account that copies PostgreSQL to the standby server";
      wantedBy = ["multi-user.target"];
      after = ["postgresql.target"];
      requires = ["postgresql.target"];
      path = [config.services.postgresql.package];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "postgres";
        LoadCredential = "password:${password}";
      };
      # psql reads the file itself, so the password is in no command line.
      script = ''
        psql -X -q -v ON_ERROR_STOP=1 -d postgres <<'SQL'
        \set pw `cat "$CREDENTIALS_DIRECTORY/password"`
        alter role standby password :'pw';
        SQL
      '';
    };
  }
