# Bluesky PDS using the NixOS module (replaces the docker compose setup).
#
# Secrets: your existing pds.env is used as-is from /var/lib/secrets/pds.env
# (root:root 0600, never in the Nix store). It provides PDS_HOSTNAME,
# PDS_JWT_SECRET, PDS_ADMIN_PASSWORD, PDS_PLC_ROTATION_KEY_K256_PRIVATE_KEY_HEX,
# email settings, etc.
#
# The docker setup pointed PDS_DATA_DIRECTORY/PDS_BLOBSTORE_DISK_LOCATION at
# /pds. pdsPaths is loaded *after* pds.env so it overrides those paths with the
# NixOS locations, without having to edit pds.env.
#
# Data: the contents of pds/service/data (account/sequencer/did_cache sqlite
# + WAL files, actors/, blocks/) go to /var/lib/pds, owned by pds:pds.
{
  pkgs,
  site,
  ...
}: let
  dataDir = "/var/lib/pds";

  pdsPaths = pkgs.writeText "pds-nixos-paths.env" ''
    PDS_PORT=3002
    PDS_DATA_DIRECTORY=${dataDir}
    PDS_BLOBSTORE_DISK_LOCATION=${dataDir}/blocks
  '';
in {
  services.bluesky-pds = {
    enable = true;

    settings = {
      # <id-domain>.conf proxies to 127.0.0.1:3002.
      PDS_PORT = 3002;
      PDS_DATA_DIRECTORY = dataDir;
      PDS_BLOBSTORE_DISK_LOCATION = "${dataDir}/blocks";
      # Required by the module; the value in pds.env takes precedence.
      PDS_HOSTNAME = "pds.${site.domain.id}";
    };

    # Later files override earlier ones; both override `settings`.
    environmentFiles = [
      "/var/lib/secrets/pds.env"
      pdsPaths
    ];

    pdsadmin.enable = true; # `sudo pdsadmin account list`, create-invite-code, ...
  };

  systemd.services.bluesky-pds.unitConfig.ConditionPathExists = "/var/lib/secrets/pds.env";

  systemd.tmpfiles.rules = [
    "d /var/lib/secrets 0700 root root -"
  ];
}
