# Plex + Jellyfin on one container with the host's AMD iGPU for VA-API transcoding.
# Replaces Plex on CT 123 (Ubuntu, .241) and Jellyfin on CT 129 (Ubuntu, .38; the
# *arr apps stay there).
#
#   Plex      :32400  data /var/lib/plex/Plex Media Server   (edge: plex.<lab-domain>)
#   Jellyfin  :8096   data /var/lib/jellyfin, config /var/lib/jellyfin/config,
#                     cache /var/cache/jellyfin              (edge: jellyfin.<lab-domain>)
#
# Media is bind-mounted by Proxmox (see hosts/media/hardware-configuration.nix).
{ lib, pkgs, ... }:
let
  # nixpkgs 26.11 has Plex 1.43.5; the library was already on 1.43.6, so pin that.
  # Updating: change version + sha256 (nix-prefetch-url of the amd64 .deb).
  plexVersion = "1.43.6.11212-fa660d0cd";
  plexRaw = pkgs.plexRaw.overrideAttrs (_: {
    version = plexVersion;
    src = pkgs.fetchurl {
      url = "https://downloads.plex.tv/plex-media-server-new/${plexVersion}/debian/plexmediaserver_${plexVersion}_amd64.deb";
      sha256 = "0rfvw4gk6k78s5q6l0r8vyyd2mhccwk0y4a6gfml3lzrsdjwdz5z";
    };
  });
  plex = pkgs.plex.override { inherit plexRaw; };

  # Jellyfin selects the OpenCL device for AMD tone mapping with
  # device_vendor="Advanced Micro Devices" (AMD's ROCm driver's name), but Mesa's
  # rusticl reports the iGPU as "AMD", so HDR/Dolby Vision transcodes fail with
  # "No such device". This ffmpeg wrapper rewrites only that string; ffprobe and the
  # rest are the unchanged jellyfin-ffmpeg tools (Jellyfin finds ffprobe next to ffmpeg).
  ffmpegAmdOcl = pkgs.runCommand "jellyfin-ffmpeg-rusticl" { } ''
    mkdir -p $out/bin
    for f in ${pkgs.jellyfin-ffmpeg}/bin/*; do ln -s "$f" $out/bin/; done
    rm $out/bin/ffmpeg
    ln -s ${pkgs.writeShellScript "ffmpeg" ''
      args=()
      for a in "$@"; do
        args+=("''${a//device_vendor=Advanced Micro Devices/device_vendor=AMD}")
      done
      exec ${pkgs.jellyfin-ffmpeg}/bin/ffmpeg "''${args[@]}"
    ''} $out/bin/ffmpeg
  '';

  # Jellyfin's launcher (a makeWrapper script) with --ffmpeg pointed at the wrapper,
  # so Jellyfin itself isn't rebuilt.
  jellyfin = pkgs.runCommand "jellyfin-${pkgs.jellyfin.version}-rusticl"
    {
      inherit (pkgs.jellyfin) version;
      meta = pkgs.jellyfin.meta // { mainProgram = "jellyfin"; };
    }
    ''
      mkdir -p $out/bin
      substitute ${pkgs.jellyfin}/bin/jellyfin $out/bin/jellyfin \
        --replace-fail "--ffmpeg=${pkgs.jellyfin-ffmpeg}/bin/ffmpeg" "--ffmpeg=${ffmpegAmdOcl}/bin/ffmpeg"
      chmod +x $out/bin/jellyfin
    '';
in
{
  nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "plexmediaserver";

  # Mesa's radeonsi VA-API driver (/run/opengl-driver) for the passed-through iGPU,
  # plus Mesa's OpenCL (rusticl) for Jellyfin's HDR/Dolby Vision tone mapping
  # (tonemap_opencl). rusticl only exposes radeonsi when RUSTICL_ENABLE says so.
  hardware.graphics = {
    enable = true;
    extraPackages = [ pkgs.mesa.opencl ];
  };
  environment.variables.RUSTICL_ENABLE = "radeonsi";
  systemd.services.jellyfin.environment.RUSTICL_ENABLE = "radeonsi";

  # Not openFirewall (Plex/Jellyfin): they open their whole default list (DLNA,
  # companion, HTTPS, mDNS), most of which nothing here listens on. Only what is used:
  networking.firewall = {
    allowedTCPPorts = [
      32400 # Plex
      8096 # Jellyfin HTTP
    ];
    allowedUDPPorts = [
      32410 # Plex GDM discovery
      32412
      32413
      32414
      7359 # Jellyfin client discovery
    ];
  };

  services.plex = {
    enable = true;
    package = plex;
    openFirewall = false;
  };

  services.jellyfin = {
    enable = true;
    package = jellyfin;
    openFirewall = false;
    # Lets the service reach the render node. The existing encoding.xml (VA-API on
    # renderD128, tone mapping, HEVC) is kept: forceEncodingConfig stays off.
    hardwareAcceleration = {
      enable = true;
      type = "vaapi";
      device = "/dev/dri/renderD128";
    };
  };

  # gid 1000 is mapped 1:1 to the host's `zoey` group (lxc.idmap in pct config 809),
  # which owns /mnt/10tb. The media dirs are setgid + group rwx with default ACL
  # other::---, so group membership (not "other") is what keeps new downloads
  # readable.
  users.groups.media-files.gid = 1000;

  users.users.plex.extraGroups = [ "render" "video" "media-files" ];
  users.users.jellyfin.extraGroups = [ "render" "video" "media-files" ];

  # No tmpfiles rules for /mnt/*: Proxmox creates the mount targets, and a "d" rule
  # would chmod/chown the host's media directories once they're mounted.
}
