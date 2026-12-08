# Grafana (replaces CT 107 "grafana").
#
# The old grafana.ini was upstream defaults plus recording rules, so only those
# settings are carried over. Data (grafana.db, plugins/) lives in /var/lib/grafana,
# with the DB at the Debian path (see database.path).
#
# secret_key: the old instance used Grafana's built-in default, which encrypts the
# datasource credentials stored in grafana.db, so the same value is needed.
# It sits in /var/lib/secrets/grafana-secret-key (root 0600, written by
# scripts/migrate-monitoring.sh) and reaches Grafana as a systemd credential.
{site, ...}: let
  secretKey = "/var/lib/secrets/grafana-secret-key";
in {
  services.grafana = {
    enable = true;
    settings = {
      server = {
        http_addr = "0.0.0.0";
        http_port = 3000;
        # Served by the edge nginx as metrics.<lab-domain>; without this Grafana
        # builds its login redirects and links from http://localhost:3000.
        domain = "metrics.${site.domain.lab}";
        root_url = "https://metrics.${site.domain.lab}/";
      };
      # Debian layout, where the migrated DB lives. The NixOS default is
      # /var/lib/grafana/data/grafana.db, which would start an empty Grafana.
      database.path = "/var/lib/grafana/grafana.db";
      security.secret_key = "$__file{/run/credentials/grafana.service/secret-key}";
      recording_rules.enabled = true;
      "unified_alerting.prometheus_conversion".rule_query_offset = "1m";
    };
  };

  systemd.services.grafana = {
    unitConfig.ConditionPathExists = secretKey;
    serviceConfig.LoadCredential = ["secret-key:${secretKey}"];
  };

  networking.firewall.allowedTCPPorts = [3000];
}
