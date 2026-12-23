# Fluxer (chat.<mc-domain>) as one container, per
# https://docs.fluxer.com/operator/platforms/nixos/ and /operator/docker/, but on
# rootless Docker (docker compose run by a user unit) instead of Podman.
#
#   image    ghcr.io/fluxerapp/fluxer:<tag>; upgrade = change `tag`, rebuild.
#            `nixos-rebuild switch --rollback` does NOT roll back the database:
#            restore with the command the older release logs.
#   data     Docker volume `fluxer-data` -> /var/lib/fluxer (database, search
#            index, passwords and keys). Uploads stay in Backblaze B2.
#   edge     nginx on the edge (CT 802, <edge-ip>) terminates TLS and proxies to
#            :8080 (FLUXER_EDGE_MODE=proxy). Voice: 7881/tcp, 7882/udp direct.
#   settings /run/secrets/fluxer.env (sops: secrets/fluxer.env), then the
#            non-secret overrides below (later env_file wins).
{
  config,
  lib,
  pkgs,
  site,
  ...
}: let
  tag = "2026.1219.160545";
  # `edge-next`: a second edge during a move. Caddy wants a space between them.
  edges = [site.ip.edge] ++ lib.optional (site.ip ? edge-next) site.ip.edge-next;

  overrides = pkgs.writeText "fluxer-overrides.env" ''
    FLUXER_EDGE_MODE=proxy
    FLUXER_EDGE_TRUSTED_PROXIES=${lib.concatStringsSep " " edges}
    FLUXER_UPGRADE_COMMAND=Set tag to {version} in modules/fluxer.nix (fluxer/nixos) and run nixos-rebuild switch
  '';

  compose = (pkgs.formats.yaml {}).generate "fluxer-compose.yaml" {
    name = "fluxer";
    services.fluxer = {
      image = "ghcr.io/fluxerapp/fluxer:${tag}";
      restart = "unless-stopped";
      # Docker's default 10 s stop kills PostgreSQL mid-shutdown.
      stop_grace_period = "130s";
      env_file = [
        "/run/secrets/fluxer.env"
        "${overrides}"
      ];
      environment.FLUXER_INSTALL_METHOD = "compose";
      volumes = ["fluxer-data:/var/lib/fluxer"];
      ports = [
        "8080:8080"
        "7881:7881"
        "7882:7882/udp"
      ];
    };
    volumes.fluxer-data.name = "fluxer-data";
  };
in {
  apps.secrets."fluxer.env" = {};

  apps.projects.fluxer = {
    directory = "${config.apps.home}/fluxer";
    composeFiles = [compose];
    secrets = ["fluxer.env"];
  };

  systemd.tmpfiles.settings."20-fluxer"."${config.apps.home}/fluxer".d = {
    user = "apps";
    group = "apps";
    mode = "0750";
  };

  # The compose unit's own stop timeout must outlast the 130 s grace period.
  systemd.user.services.compose-fluxer.serviceConfig.TimeoutStopSec = lib.mkForce "150s";

  # 8080 only from the edge: Fluxer trusts the client address a private-network
  # peer sends, so anything else reaching 8080 could pose as any visitor.
  firewall.allowFrom =
    map (source: {
      inherit source;
      tcp = [8080];
    })
    edges;
  networking.firewall = {
    allowedTCPPorts = [7881];
    allowedUDPPorts = [7882];
  };
}
