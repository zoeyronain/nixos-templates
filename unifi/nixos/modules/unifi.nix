# UniFi Network Application (the controller), replacing the old UniFi OS Server CT.
#
# Fresh install: the admin account is created by the setup wizard on the first
# visit to https://<unifi-ip>:8443. Data (MongoDB + controller state) lives in
# /var/lib/unifi.
#
# Every port is LAN-only (firewall.allowFrom), never openFirewall: UniFi devices,
# the edge proxy and admin browsers are all on the LAN. unifi.<lab-domain> on the
# edge proxies to :8443 and is LAN-only as well.
{
  lib,
  pkgs,
  site,
  ...
}: {
  services.unifi = {
    enable = true;
    openFirewall = false;
    mongodbPackage = pkgs.mongodb-ce;
    # Memory budget for the 4096 MB CT: ~1 GB Java heap, ~1.5 GB MongoDB
    # WiredTiger cache (its default for this size), the rest for the OS.
    maximumJavaHeapSize = 1024;
  };

  # Both are unfree; allow exactly these and nothing else.
  nixpkgs.config.allowUnfreePredicate = pkg:
    builtins.elem (lib.getName pkg) [
      "unifi-controller"
      "mongodb-ce"
    ];

  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [
        8443 # web UI / API
        8080 # device inform
        6789 # mobile speed test
      ];
      udp = [
        3478 # STUN
        10001 # device discovery
      ];
    }
  ];
}
