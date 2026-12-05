# Seerr (request management for Jellyfin/Plex) on :5055, proxied by the edge as
# seerr.<lab-domain>. The package comes from nixos-unstable (flake input
# nixpkgs-unstable); the NixOS module is 26.11's. State: /var/lib/seerr (DynamicUser).
#
# Fresh install: the old Seerr CT (<seerr-old-ip>) no longer exists, so the setup
# wizard runs on first visit. Jellyfin is on this host: use http://127.0.0.1:8096.
{ pkgs-unstable, ... }:
{
  services.seerr = {
    enable = true;
    package = pkgs-unstable.seerr;
    port = 5055;
    openFirewall = true;
  };
}
