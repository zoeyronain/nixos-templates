# Log shipping (the same file in every template): Vector reads journald and the
# log files, and sends them to the hub on `monitoring` (../../monitoring/nixos,
# modules/logs.nix), which stores them in Loki. Search them in Grafana.
#
# - journald covers services and podman containers (journald log driver).
# - /var/log/**/*.log is always read; apps that log elsewhere add `logs.files`.
# - Docker's json-file logs go in `logs.dockerFiles`.
# - Only these fields are shipped: message, timestamp, host, kind, unit,
#   container, file, level. All but the first two become Loki labels. `level`
#   is the journald priority name (emerg, alert, crit, err, warning, notice,
#   info, debug) and is empty for log files and Docker logs.
# - The disk buffer rides out a hub restart; when full, new events are dropped
#   rather than filling this host's disk.
{
  config,
  lib,
  site,
  ...
}: let
  cfg = config.logs;
  host = builtins.toJSON config.networking.hostName;
  hasDocker = cfg.dockerFiles != [];
in {
  options.logs = {
    hub = lib.mkOption {
      type = lib.types.str;
      default = "${site.ip.monitoring}:6000";
      description = "Vector hub (host:port) the logs are sent to.";
    };
    files = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Log file globs to read besides /var/log/**/*.log.";
    };
    dockerFiles = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      example = ["/var/lib/docker/containers/*/*-json.log"];
      description = "Globs of Docker json-file container logs.";
    };
  };

  config = {
    services.vector = {
      enable = true;
      journaldAccess = true;
      settings = {
        data_dir = "/var/lib/vector";

        sources =
          {
            journal = {
              type = "journald";
              # Its own messages about shipping would be shipped again.
              exclude_units = ["vector.service"];
            };
            files = {
              type = "file";
              include = ["/var/log/**/*.log"] ++ cfg.files;
              exclude = ["/var/log/journal/**"];
              # No backfill of old files on first start.
              ignore_older_secs = 86400;
            };
          }
          // lib.optionalAttrs hasDocker {
            docker = {
              type = "file";
              include = cfg.dockerFiles;
              ignore_older_secs = 86400;
            };
          };

        transforms =
          {
            shape_journal = {
              type = "remap";
              inputs = ["journal"];
              # Unit names that change on every run are collapsed, so they don't
              # each become their own Loki stream.
              source = ''
                unit = to_string(._SYSTEMD_UNIT) ?? ""
                if ._TRANSPORT == "kernel" { unit = "kernel" }
                unit = replace(unit, r'^session-.+\.scope$', "session.scope")
                unit = replace(unit, r'^run-.+\.(service|scope)$', "run.service")
                unit = replace(unit, r'^[0-9a-f]{64}.*\.(service|timer)$', "podman-healthcheck.service")
                levels = {"0": "emerg", "1": "alert", "2": "crit", "3": "err", "4": "warning", "5": "notice", "6": "info", "7": "debug"}
                level = to_string(get(levels, [to_string(.PRIORITY) ?? "9"]) ?? null) ?? ""
                . = {
                  "message": .message,
                  "timestamp": .timestamp,
                  "host": ${host},
                  "kind": "journald",
                  "unit": unit,
                  "container": to_string(.CONTAINER_NAME) ?? "",
                  "file": "",
                  "level": level,
                }
              '';
            };
            shape_files = {
              type = "remap";
              inputs = ["files"];
              source = ''
                . = {
                  "message": .message,
                  "timestamp": .timestamp,
                  "host": ${host},
                  "kind": "file",
                  "unit": "",
                  "container": "",
                  "file": .file,
                  "level": "",
                }
              '';
            };
          }
          // lib.optionalAttrs hasDocker {
            shape_docker = {
              type = "remap";
              inputs = ["docker"];
              # json-file lines are {"log":"...\n","stream":"stdout","time":"..."};
              # the container is identified by its id (from the directory name).
              source = ''
                path = to_string!(.file)
                line = to_string!(.message)
                ts = .timestamp
                parsed, err = parse_json(line)
                if err == null && is_object(parsed) {
                  line = strip_whitespace(to_string(parsed.log) ?? line)
                  ts = parse_timestamp(to_string(parsed.time) ?? "", "%+") ?? ts
                }
                id = parse_regex(path, r'/containers/(?P<id>[0-9a-f]{12})') ?? {}
                . = {
                  "message": line,
                  "timestamp": ts,
                  "host": ${host},
                  "kind": "docker",
                  "unit": "",
                  "container": id.id || "",
                  "file": "",
                  "level": "",
                }
              '';
            };
          };

        sinks.hub = {
          type = "vector";
          inputs =
            ["shape_journal" "shape_files"]
            ++ lib.optional hasDocker "shape_docker";
          # Plaintext on the LAN. Without the scheme the sink tries TLS.
          address = "http://${cfg.hub}";
          buffer = {
            type = "disk";
            max_size = 268435488; # Vector's minimum disk buffer (256 MiB)
            when_full = "drop_newest";
          };
        };
      };
    };

    # Read-only access to every log file, whoever owns it.
    systemd.services.vector.serviceConfig = {
      AmbientCapabilities = lib.mkForce "CAP_DAC_READ_SEARCH";
      CapabilityBoundingSet = "CAP_DAC_READ_SEARCH";
    };
  };
}
