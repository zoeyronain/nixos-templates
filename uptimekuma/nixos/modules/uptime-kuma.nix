# Uptime Kuma 2.5 (replaces the Debian community-script CT 122, which ran 2.5.8 from
# /opt/uptime-kuma as root). SQLite database; HTTP on :3001, TLS ends on edge
# (edge/nixos/nginx/conf.d/uptime.<lab-domain>.conf -> <uptimekuma-ip>:3001).
#
# The NixOS module runs it as a DynamicUser, so the data lives in
# /var/lib/private/uptime-kuma (reached through /var/lib/uptime-kuma).
# The service won't start until kuma.db is there: a fresh Uptime Kuma would
# otherwise offer its "create admin account" page to anyone who reaches it.
{site, ...}: let
  dataDir = "/var/lib/private/uptime-kuma";
in {
  services.uptime-kuma = {
    enable = true;
    settings = {
      HOST = "0.0.0.0";
      PORT = "3001";
    };
  };

  systemd.services.uptime-kuma.unitConfig.ConditionPathExists = "${dataDir}/kuma.db";

  # Reverse-proxied by the edge; reachable from the LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [3001];
    }
  ];
}
