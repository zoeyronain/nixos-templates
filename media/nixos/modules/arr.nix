# Sonarr, Radarr, Lidarr, Prowlarr, Bazarr and Unpackerr, moved here from CT 129
# (Ubuntu) on 2026-12-03. All on this host, so they reach each other on 127.0.0.1;
# Sonarr/Radarr/Prowlarr send downloads to Deluge on the Proxmox host (<pve-ip>:8112),
# which writes to /mnt/10tb/torrents (the same path here, via the mp0 bind mount).
#
#   Sonarr 8989   /var/lib/sonarr     root folder /mnt/10tb/Jellyfin/TV/
#   Radarr 7878   /var/lib/radarr     root folder /mnt/10tb/Jellyfin/Movies/
#   Lidarr 8686   /var/lib/lidarr
#   Prowlarr 9696 /var/lib/private/prowlarr (upstream module uses DynamicUser)
#   Bazarr 6767   /var/lib/bazarr     (edge: bazarr.<lab-domain>)
#   Unpackerr     config /var/lib/secrets/unpackerr.conf (holds API keys; root 0600,
#                 passed in with LoadCredential), watches /mnt/10tb/torrents
#
# Apps that write into the libraries run in group media-files (gid 1000 = the host's
# `zoey`, owner of /mnt/10tb) with UMask 0002, so imported files stay group-writable and
# readable by Plex/Jellyfin (the media dirs are setgid with default ACL other::---).
{
  lib,
  pkgs,
  ...
}: let
  # nixpkgs (stable and unstable) has 0.16.1; CT 129 already ran 1.0.1, so pin the
  # official static release binary. Updating: change version + hash
  # (nix-prefetch-url --unpack <release tarball url>).
  unpackerrVersion = "1.0.1";
  unpackerr = pkgs.stdenvNoCC.mkDerivation {
    pname = "unpackerr";
    version = unpackerrVersion;
    src = pkgs.fetchzip {
      url = "https://github.com/Unpackerr/unpackerr/releases/download/v${unpackerrVersion}/unpackerr_${unpackerrVersion}_linux_amd64.tar.gz";
      sha256 = "11qrffh789qpv0scgpnw0kpdlmqh66nq8afl6sbn7fcfcidf90si";
      stripRoot = false;
    };
    installPhase = ''
      install -Dm755 unpackerr $out/bin/unpackerr
      install -Dm644 unpackerr.conf.example $out/share/unpackerr/unpackerr.conf.example
    '';
    meta = {
      description = "Extracts downloads for Sonarr/Radarr (official static build)";
      license = lib.licenses.mit;
      mainProgram = "unpackerr";
    };
  };

  # Same knobs for the apps that write into the media library.
  mediaWriter = name: dataDir: {
    services.${name} = {
      enable = true;
      inherit dataDir;
      group = "media-files";
      openFirewall = true;
    };
    systemd.services.${name}.serviceConfig.UMask = lib.mkForce "0002";
  };
in
  lib.mkMerge [
    (mediaWriter "sonarr" "/var/lib/sonarr")
    (mediaWriter "radarr" "/var/lib/radarr")
    (mediaWriter "lidarr" "/var/lib/lidarr")
    {
      services.prowlarr = {
        enable = true;
        openFirewall = true;
      };

      services.bazarr = {
        enable = true;
        dataDir = "/var/lib/bazarr";
        group = "media-files"; # writes .srt files next to the media
        openFirewall = true;
      };
      systemd.services.bazarr.serviceConfig.UMask = lib.mkForce "0002";

      users.users.unpackerr = {
        isSystemUser = true;
        group = "media-files";
      };
      systemd.services.unpackerr = {
        description = "Unpackerr";
        wantedBy = ["multi-user.target"];
        wants = ["network-online.target"];
        after = ["network-online.target" "sonarr.service" "radarr.service"];
        unitConfig.ConditionPathExists = "/var/lib/secrets/unpackerr.conf";
        serviceConfig = {
          User = "unpackerr";
          Group = "media-files";
          UMask = "0002";
          LoadCredential = "unpackerr.conf:/var/lib/secrets/unpackerr.conf";
          ExecStart = "${lib.getExe unpackerr} --config %d/unpackerr.conf";
          Restart = "always";
          RestartSec = "10s";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ReadWritePaths = ["/mnt/10tb/torrents"];
          ProtectHome = true;
          PrivateTmp = true;
        };
      };
    }
  ]
