# FFmpeg 9.1 for the tools that use nixpkgs' ffmpeg here: Bazarr, Lidarr's chromaprint
# (fpcalc decodes downloaded audio with libavcodec), and ffprobe from ffmpeg-headless. nixpkgs 26.11 and nixos-unstable both still ship 9.0.2, which
# Dependency-Track flags with 169 CVEs. Checked 2026-12-06 against the fix commits
# named in the CVE records: 9.1 (with its release-branch backports) contains 159 of
# the ~162 not fixed in 9.0.2; 3 have no released fix yet.
# Only these two get it: replacing pkgs.ffmpeg globally would rebuild everything that
# links it. Jellyfin uses jellyfin-ffmpeg, Sonarr/Radarr their own bundled ffprobe,
# Plex its own transcoder; none of them is affected by this file.
# Drop this module once nixpkgs ships ffmpeg >= 9.1.
{
  lib,
  pkgs,
  ...
}: let
  v91 = {
    version = "9.1";
    hash = "sha256-XK9nk9wqoINbMqjTE6dWm4E5b3wmke4vsqeHshgu6UQ=";
  };
  # nixpkgs' recipe is written for 9.0.x: 9.1 already contains its openapv-1.1-compat
  # patch, and dropped configure options it still passes.
  removedFlags = ["--disable-opengl" "--enable-opengl"];
  bump = p:
    (p.override v91).overrideAttrs (o: {
      patches = builtins.filter (x: !lib.hasInfix "openapv-1.1-compat" (toString x)) o.patches;
      configureFlags = builtins.filter (f: !builtins.elem f removedFlags) o.configureFlags;
    });
  ffmpeg = bump pkgs.ffmpeg;
  ffmpeg-headless = bump pkgs.ffmpeg-headless;
in {
  services.bazarr.package = pkgs.bazarr.override {inherit ffmpeg;};
  services.lidarr.package = pkgs.lidarr.override {
    chromaprint = pkgs.chromaprint.override {inherit ffmpeg-headless;};
  };
  environment.systemPackages = [ffmpeg-headless]; # ffprobe for checking media
}
