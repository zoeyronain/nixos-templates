# Host metrics (the same file in every template except incus): node-exporter on
# port 9101, reachable from the `monitoring` host only. Prometheus scrapes it as
# job "node" (monitoring/nixos/modules/prometheus.nix) and the "Fleet health"
# dashboard (dashboards.nix) shows what is wrong.
#
# 9101 because amp's own metrics already use 9100. The systemd collector is what
# reports failed units. The firewalld backend ignores `openFirewall`, so the
# port is opened with `firewall.allowFrom`.
{site, ...}: {
  services.prometheus.exporters.node = {
    enable = true;
    port = 9101;
    openFirewall = false;
    enabledCollectors = ["systemd"];
  };

  firewall.allowFrom = [
    {
      source = site.ip.monitoring;
      tcp = [9101];
    }
  ];
}
