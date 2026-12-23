# Dependency-Track 5.2 (OWASP): one CycloneDX SBOM per NixOS host, matched against
# vulnerability data, with alerts. nixpkgs only has v4 (EOL 2026-12), so the official
# v5 images run under podman. Their definitions come from ../compose/docker-compose.yml
# via compose2nix (./dtrack-containers.nix, generated; regenerate, don't edit); this
# file adds everything site- or host-specific. PostgreSQL is provided by NixOS.
#
# All containers use host networking (no bridges in the unprivileged LXC; the CT needs
# nesting=1 and keyctl=1 for podman, as authentik). Ports on this host:
#   80    nginx: /api/ -> API server, everything else -> frontend (edge proxies here)
#   8080  API server (REST API)            } not opened in the firewall;
#   9000  API server health + metrics      } nginx and local checks only
#   8081  frontend (127.0.0.1 only)
#   5432  PostgreSQL (localhost only)
# Units: podman-dtrack-apiserver, podman-dtrack-frontend, dtrack-db-password.
#
# Secrets, root 0600, never in the Nix store (sops, ../secrets/ -> /var/lib/secrets/):
#   dtrack.env             DT_DATASOURCE_PASSWORD=... (API server + the DB role)
#   smtp-password          } read by scripts/configure-alerts.sh only
#   discord-webhook        }
#   dtrack-admin-api-key   }
# The containers don't start until dtrack.env exists and the role password is set.
#
# State:
#   /var/lib/dtrack           the API server's data dir (/data in the container),
#                             including the key that encrypts secrets stored in the DB
#                             (SMTP password etc.); without it those must be re-entered
#                             (re-run scripts/configure-alerts.sh)
#   PostgreSQL database dtrack, nightly dump to /var/backup/postgresql (03:45)
#
# First run, alerts, upgrades: ../README.md.
{
  config,
  lib,
  pkgs,
  site,
  ...
}: let
  envFile = "/var/lib/secrets/dtrack.env";
  url = "https://dtrack.${site.domain.lab}";
  issuer = "https://auth.${site.domain.id}/application/o/dependency-track/";

  # Start only once the secrets exist and the database accepts the password.
  containerUnit = {
    after = ["dtrack-db-password.service" "postgresql.service"];
    requires = ["dtrack-db-password.service"];
    unitConfig.ConditionPathExists = envFile;
  };
in {
  imports = [./dtrack-containers.nix];

  virtualisation.podman.enable = true;
  virtualisation.oci-containers.backend = "podman";

  virtualisation.oci-containers.containers = {
    dtrack-apiserver = {
      environment = {
        DT_OIDC_ISSUER = issuer;
      };
      environmentFiles = [envFile];
    };
    dtrack-frontend.environment = {
      API_BASE_URL = url;
      OIDC_ISSUER = issuer;
    };
  };

  # A changed env file (new DB password) re-sets the role password, then restarts the
  # API server so it reconnects with the new one.
  gitops.restartUnits."dtrack.env" = ["dtrack-db-password.service" "podman-dtrack-apiserver.service"];

  systemd.services.podman-dtrack-apiserver = containerUnit;
  systemd.services.podman-dtrack-frontend = containerUnit;

  environment.etc."dtrack/frontend-default.conf.template".source = ../compose/frontend-default.conf.template;

  # --- PostgreSQL ---------------------------------------------------------------
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_18;
    ensureDatabases = ["dtrack"];
    ensureUsers = [
      {
        name = "dtrack";
        ensureDBOwnership = true;
      }
    ];
    # The API server shares the host network and connects over TCP to localhost.
    authentication = lib.mkForce ''
      local all all peer
      host dtrack dtrack 127.0.0.1/32 scram-sha-256
      host dtrack dtrack ::1/128 scram-sha-256
    '';
  };

  # Sets the dtrack role's password from the env file (the same value the API server
  # uses), without putting it in the Nix store or on a command line.
  systemd.services.dtrack-db-password = {
    description = "Set the dtrack PostgreSQL role password";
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
      pw=$(sed -n 's/^DT_DATASOURCE_PASSWORD=//p' "$CREDENTIALS_DIRECTORY/env")
      [ -n "$pw" ] || { echo "DT_DATASOURCE_PASSWORD missing" >&2; exit 1; }
      esc=$(printf '%s' "$pw" | sed "s/'/'''/g")
      printf "ALTER ROLE dtrack WITH LOGIN PASSWORD '%s';\n" "$esc" | psql -q -v ON_ERROR_STOP=1 -d postgres
    '';
  };

  services.postgresqlBackup = {
    enable = true;
    databases = ["dtrack"];
    location = "/var/backup/postgresql";
    compression = "zstd";
    startAt = "*-*-* 03:45:00";
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/secrets 0700 root root -"
    # uid 1000 (gid 0) is the API server's user inside the image
    "d /var/lib/dtrack 0750 1000 0 -"
  ];

  # --- nginx: one origin for the frontend and the API -------------------------------
  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    virtualHosts."dtrack.${site.domain.lab}" = {
      default = true;
      extraConfig = ''
        # SBOM uploads (one CycloneDX file per host)
        client_max_body_size 50M;
      '';
      locations."/api/" = {
        proxyPass = "http://127.0.0.1:8080";
        extraConfig = "proxy_read_timeout 300s;";
      };
      locations."/".proxyPass = "http://127.0.0.1:8081";
    };
  };

  # Only the edge reaches nginx (TLS ends there). `edge-next`: a second edge during a move.
  firewall.allowFrom =
    map (source: {
      inherit source;
      tcp = [80];
    })
    ([site.ip.edge] ++ lib.optional (site.ip ? edge-next) site.ip.edge-next);
  # The podman module opens DNS on podman+ bridges; every container here uses host
  # networking, so there are none, and the firewalld backend has no per-interface rules.
  networking.firewall.interfaces = lib.mkForce {};
}
