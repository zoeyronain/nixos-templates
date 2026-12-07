# Log hub: every host's Vector (vector-agent.nix, this one included) sends to
# the `vector` source here, which stores the lines in Loki. Grafana gets the
# "Loki" datasource; Loki listens on localhost only.
#
# Retention is 14 days (limits_config.retention_period, applied by the
# compactor). Loki and Prometheus share this CT's root disk.
{site, ...}: let
  port = 6000;
  lokiUrl = "http://127.0.0.1:3100";
  retention = "336h";
in {
  services.loki = {
    enable = true;
    configuration = {
      auth_enabled = false;
      analytics.reporting_enabled = false;
      server = {
        http_listen_address = "127.0.0.1";
        http_listen_port = 3100;
        grpc_listen_address = "127.0.0.1";
        grpc_listen_port = 9095;
        log_level = "warn";
      };
      common = {
        path_prefix = "/var/lib/loki";
        instance_addr = "127.0.0.1";
        replication_factor = 1;
        ring.kvstore.store = "inmemory";
        storage.filesystem = {
          chunks_directory = "/var/lib/loki/chunks";
          rules_directory = "/var/lib/loki/rules";
        };
      };
      schema_config.configs = [
        {
          from = "2024-01-01";
          store = "tsdb";
          object_store = "filesystem";
          schema = "v13";
          index = {
            prefix = "index_";
            period = "24h";
          };
        }
      ];
      compactor = {
        working_directory = "/var/lib/loki/compactor";
        retention_enabled = true;
        delete_request_store = "filesystem";
      };
      limits_config = {
        retention_period = retention;
        reject_old_samples = true;
        reject_old_samples_max_age = retention;
        ingestion_rate_mb = 8;
        ingestion_burst_size_mb = 16;
      };
    };
  };

  # Merged with the agent's settings: one Vector runs both here.
  services.vector.settings = {
    sources = {
      spokes = {
        type = "vector";
        address = "0.0.0.0:${toString port}";
      };
      vector_metrics.type = "internal_metrics";
    };
    sinks = {
      loki = {
        type = "loki";
        inputs = ["spokes"];
        endpoint = lokiUrl;
        encoding.codec = "text";
        labels = {
          host = "{{ host }}";
          source = "{{ kind }}";
          unit = "{{ unit }}";
          container = "{{ container }}";
          file = "{{ file }}";
          level = "{{ level }}";
        };
        buffer = {
          type = "disk";
          max_size = 268435488;
          when_full = "block";
        };
      };
      metrics = {
        type = "prometheus_exporter";
        inputs = ["vector_metrics"];
        address = "127.0.0.1:9598";
      };
    };
  };

  logs.hub = "127.0.0.1:${toString port}";

  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [port];
    }
  ];

  services.grafana.provision = {
    enable = true;
    datasources.settings = {
      apiVersion = 1;
      datasources = [
        {
          name = "Loki";
          uid = "loki";
          type = "loki";
          access = "proxy";
          url = lokiUrl;
        }
      ];
    };
  };
}
