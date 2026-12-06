# Orb sensor (replaces community-script CT 121 "orb").
#
# Same unit as the .deb ships (`orb sensor`, user orb, CAP_NET_RAW for ping), plus
# a state directory and some hardening. Orb keeps its identity and settings in
# ~orb/.config/orb, so the orb user's home is /var/lib/orb (systemd StateDirectory).
#
# First start: link the sensor to the Orb account once, as the orb user:
#   sudo -u orb -H orb link
# and open the printed URL. The link survives restarts and rebuilds (it lives in
# /var/lib/orb, not in the store).
{ pkgs, lib, site, ... }:
let
  orb = pkgs.callPackage ../pkgs/orb.nix { };
in
{
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "orb" ];

  users.users.orb = {
    isSystemUser = true;
    group = "orb";
    home = "/var/lib/orb";
    description = "Orb sensor";
  };
  users.groups.orb = { };

  # `orb link`, `orb version`, `orb listen` for the admin (run them as the orb user).
  environment.systemPackages = [ orb ];

  systemd.services.orb = {
    description = "Orb Sensor";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      ExecStart = "${lib.getExe orb} sensor";
      User = "orb";
      Group = "orb";
      StateDirectory = "orb";
      StateDirectoryMode = "0750";
      Environment = [ "HOME=/var/lib/orb" ];
      AmbientCapabilities = [ "CAP_NET_RAW" ];
      CapabilityBoundingSet = [ "CAP_NET_RAW" ];
      Restart = "on-failure";
      RestartSec = 5;

      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      ProtectControlGroups = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      RestrictSUIDSGID = true;
      LockPersonality = true;
    };
  };

  # The Orb app finds and talks to the sensor on the LAN: 7443 (local API; the sensor
  # listens on both tcp and udp) and mDNS on 5353/udp. LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [ 7443 ];
      udp = [
        5353
        7443
      ];
    }
  ];
}
