# authentik 2026.11 (replaces the Debian community-script CT 142, which ran it with
# Docker Compose in /root). nixpkgs and authentik-nix are both behind the version the
# database is on (2026.5.6 / 2026.8.7 vs 2026.11.0), and authentik can't downgrade,
# so the official images run under podman, pinned by tag + digest, with PostgreSQL
# provided by NixOS.
#
# All containers use host networking (no bridges or iptables inside the unprivileged
# LXC). Ports on this host:
#   9000  server HTTP     (local only, not opened: the LDAP outpost talks to the server here)
#   9443  server HTTPS    (self-signed; edge: auth.<id-domain>.conf -> :9443)
#   9300  server metrics  (Prometheus on CT 803 scrapes it)
#   9001/9444/9301  worker http/https/metrics (localhost only; it would otherwise
#                   take the server's 9000/9443/9300)
#   389   LDAP outpost    (Nextcloud's LDAP backend uses ldap://<authentik-ip>)
#   636   LDAPS outpost
#   9302  LDAP outpost metrics (localhost only)
#
# Secrets, root 0600, never in the Nix store:
#   /var/lib/secrets/authentik.env       AUTHENTIK_SECRET_KEY, AUTHENTIK_POSTGRESQL__PASSWORD,
#                                        AUTHENTIK_EMAIL__USERNAME, AUTHENTIK_EMAIL__PASSWORD
#   /var/lib/secrets/authentik-ldap.env  AUTHENTIK_TOKEN (the LDAP outpost's token)
# The containers don't start until these exist, so a fresh install can't run
# authentik's migrations against an empty database before the real one is restored.
#
# Upgrading: bump `version` and both digests (`podman pull` the new tag, then
# `podman image inspect --format '{{index .RepoDigests 0}}'`), rebuild. authentik
# migrates the database on start; postgresqlBackup keeps a nightly dump first.
{
  config,
  lib,
  pkgs,
  site,
  ...
}: let
  version = "2026.11.1";
  serverImage = "ghcr.io/goauthentik/server:${version}@sha256:14657b22a2a406c7f33bf4884c6bef5ae69ac328fd9e8df183adccd9b28f1c9d";
  ldapImage = "ghcr.io/goauthentik/ldap:${version}@sha256:883a8de66da87649d1332c57546cfe3d9d05c6bf0e6c76d1e961f70e1c8c4b61";

  stateDir = "/var/lib/authentik";
  envFile = "/var/lib/secrets/authentik.env";
  ldapEnvFile = "/var/lib/secrets/authentik-ldap.env";

  # Shared by server and worker (non-secret part; secrets come from envFile).
  coreEnv = {
    AUTHENTIK_POSTGRESQL__HOST = "127.0.0.1";
    AUTHENTIK_POSTGRESQL__NAME = "authentik";
    AUTHENTIK_POSTGRESQL__USER = "authentik";
    AUTHENTIK_HOST = "https://auth.${site.domain.id}";
    AUTHENTIK_EMAIL__HOST = "live.smtp.mailtrap.io";
    AUTHENTIK_EMAIL__PORT = "587";
    AUTHENTIK_EMAIL__USE_TLS = "true";
    AUTHENTIK_EMAIL__USE_SSL = "false";
    AUTHENTIK_EMAIL__TIMEOUT = "10";
    AUTHENTIK_EMAIL__FROM = site.email.authentikFrom;
  };

  coreContainer = cmd: extraEnv: volumes: {
    image = serverImage;
    cmd = [cmd];
    environment = coreEnv // extraEnv;
    environmentFiles = [envFile];
    inherit volumes;
    extraOptions = [
      "--network=host"
      "--shm-size=512m"
    ];
  };

  # Start only once the secrets exist and the database is reachable with them.
  containerUnit = secret: {
    after = ["authentik-db-password.service"];
    requires = ["authentik-db-password.service"];
    unitConfig.ConditionPathExists = secret;
  };
in {
  virtualisation.podman.enable = true;
  virtualisation.oci-containers.backend = "podman";
  virtualisation.oci-containers.containers = {
    authentik-server = coreContainer "server" {} [
      "${stateDir}/data:/data"
      "${stateDir}/custom-templates:/templates"
    ];

    authentik-worker =
      coreContainer "worker"
      {
        # The worker binds http/https/metrics too (health endpoints); keep it
        # off the server's ports.
        AUTHENTIK_LISTEN__HTTP = "127.0.0.1:9001";
        AUTHENTIK_LISTEN__HTTPS = "127.0.0.1:9444";
        AUTHENTIK_LISTEN__METRICS = "127.0.0.1:9301";
      }
      [
        "${stateDir}/data:/data"
        "${stateDir}/certs:/certs"
        "${stateDir}/custom-templates:/templates"
      ];

    # Deployed by NixOS, not by authentik: the outpost's "integration" in authentik
    # is set to none (manual deployment). It talks to the server locally.
    authentik-ldap = {
      image = ldapImage;
      environment = {
        AUTHENTIK_HOST = "http://127.0.0.1:9000";
        AUTHENTIK_HOST_BROWSER = "https://auth.${site.domain.id}";
        AUTHENTIK_INSECURE = "false";
        AUTHENTIK_LISTEN__LDAP = "[::]:389";
        AUTHENTIK_LISTEN__LDAPS = "[::]:636";
        AUTHENTIK_LISTEN__METRICS = "127.0.0.1:9302";
      };
      environmentFiles = [ldapEnvFile];
      dependsOn = ["authentik-server"];
      extraOptions = ["--network=host"];
    };
  };

  systemd.services.podman-authentik-server = containerUnit envFile;
  systemd.services.podman-authentik-worker = containerUnit envFile;
  systemd.services.podman-authentik-ldap = {
    unitConfig.ConditionPathExists = ldapEnvFile;
  };

  # The outpost image runs as a non-root user; let it bind 389/636 directly.
  # (Namespaced sysctl, so it only affects this container's network namespace.)
  boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 389;

  # --- PostgreSQL ---------------------------------------------------------------
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_16; # same major as the old postgres:16-alpine (16.16)
    ensureDatabases = ["authentik"];
    ensureUsers = [
      {
        name = "authentik";
        ensureDBOwnership = true;
      }
    ];
    # Containers share the host network and connect over TCP to localhost.
    authentication = lib.mkForce ''
      local all all peer
      host authentik authentik 127.0.0.1/32 scram-sha-256
      host authentik authentik ::1/128 scram-sha-256
    '';
  };

  # Sets the authentik role's password from the env file (the same value the
  # containers use), without putting it in the Nix store or on a command line.
  systemd.services.authentik-db-password = {
    description = "Set the authentik PostgreSQL role password";
    after = ["postgresql.service" "postgresql-setup.service"];
    requires = ["postgresql.service"];
    unitConfig.ConditionPathExists = envFile;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      User = "postgres";
      LoadCredential = "env:${envFile}";
    };
    path = [config.services.postgresql.package];
    script = ''
      pw=$(sed -n 's/^AUTHENTIK_POSTGRESQL__PASSWORD=//p' "$CREDENTIALS_DIRECTORY/env")
      [ -n "$pw" ] || { echo "AUTHENTIK_POSTGRESQL__PASSWORD missing" >&2; exit 1; }
      esc=$(printf '%s' "$pw" | sed "s/'/'''/g")
      printf "ALTER ROLE authentik WITH LOGIN PASSWORD '%s';\n" "$esc" | psql -q -v ON_ERROR_STOP=1 -d postgres
    '';
  };

  services.postgresqlBackup = {
    enable = true;
    databases = ["authentik"];
    location = "/var/backup/postgresql";
    compression = "zstd";
    startAt = "*-*-* 03:15:00";
  };

  systemd.tmpfiles.rules = [
    # Made by hand at the move with 0700 for root, so the dump (user postgres) never got in.
    # 0711: passing through is enough; nobody else can list it.
    "d /var/backup 0711 root root -"
    "z /var/backup/*.dump 0600 root root -"
    "d /var/lib/secrets 0700 root root -"
    "d ${stateDir} 0755 root root -"
    # uid 1000 is the `authentik` user inside the images
    "d ${stateDir}/data 0775 1000 1000 -"
    "d ${stateDir}/certs 0755 1000 1000 -"
    "d ${stateDir}/custom-templates 0755 root root -"
  ];

  # 9000 stays closed: only the LDAP outpost on this host uses it (127.0.0.1).
  networking.firewall.allowedTCPPorts = [
    9443
    389
    636
  ];
  # Metrics: only monitoring scrapes them (common/modules/firewall.nix).
  firewall.allowFrom = [
    {
      source = site.ip.monitoring;
      tcp = [9300];
    }
  ];
  # The podman module opens DNS on podman+ bridges; every container here uses host
  # networking, so there are none, and the firewalld backend has no per-interface rules.
  networking.firewall.interfaces = lib.mkForce {};
}
