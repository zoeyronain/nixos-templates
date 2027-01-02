# Grafana dashboards that show only what is wrong (provisioned, read-only in the UI):
#
# - "Fleet health": Prometheus. Hosts down, failed systemd units, full disks, memory
#   pressure, high load, log pipeline down. Every table is empty when all is well.
# - "Important errors": Loki. Journald priority err and above, failed units / OOM /
#   crashes, and ERROR/FATAL/PANIC lines from log files and Docker.
#
# Written in Nix and rendered to JSON, so the datasource uids and the host list live
# in one place. The Prometheus datasource is the one migrated into grafana.db (uid
# below); Loki is provisioned in logs.nix.
{
  pkgs,
  site,
  ...
}: let
  prom = {
    type = "prometheus";
    uid = "ef94on0p4969sa";
  };
  loki = {
    type = "loki";
    uid = "loki";
  };

  hosts = [
    "monitoring"
    "amp"
    "authentik"
    "bookorbit"
    "bookstack"
    "builder"
    "cache"
    "dtrack"
    "edge"
    "elasticsearch"
    "fluxer"
    "forgejo"
    "immich"
    "media"
    "mysql"
    "nextcloud"
    "nitter"
    "pihole"
    "postgres"
    "technitium"
    "thelounge"
    "trek"
    "twingate-connector"
    "unifi"
    "uptimekuma"
    "vaultwarden"
  ];

  pos = x: y: w: h: {inherit x y w h;};
  noProblems = "None, all good";
  hideColumns = {
    id = "organize";
    options.excludeByName = {
      Time = true;
      __name__ = true;
      job = true;
      Value = false;
    };
  };

  # A single number that turns red when above zero (or when `invert`, below one).
  stat = {
    id,
    title,
    ds,
    expr,
    grid,
    invert ? false,
  }: {
    inherit id title;
    gridPos = grid;
    type = "stat";
    datasource = ds;
    targets = [
      {
        inherit expr;
        refId = "A";
        instant = true;
      }
    ];
    fieldConfig.defaults = {
      noValue = "0";
      thresholds = {
        mode = "absolute";
        steps =
          if invert
          then [
            {
              color = "red";
              value = null;
            }
            {
              color = "green";
              value = 1;
            }
          ]
          else [
            {
              color = "green";
              value = null;
            }
            {
              color = "red";
              value = 1;
            }
          ];
      };
    };
    options = {
      colorMode = "background";
      graphMode = "none";
      reduceOptions.calcs = ["lastNotNull"];
    };
  };

  # A table of problems: the query only returns rows that are wrong.
  problems = {
    id,
    title,
    ds,
    expr,
    grid,
    unit ? "short",
  }: {
    inherit id title;
    gridPos = grid;
    type = "table";
    datasource = ds;
    targets = [
      {
        inherit expr;
        refId = "A";
        instant = true;
        format = "table";
      }
    ];
    transformations = [hideColumns];
    fieldConfig.defaults = {
      inherit unit;
      noValue = noProblems;
    };
    options.showHeader = true;
  };

  # One line per host over time, one point per minute.
  usage = {
    id,
    title,
    expr,
    grid,
  }: {
    inherit id title;
    gridPos = grid;
    type = "timeseries";
    datasource = prom;
    targets = [
      {
        inherit expr;
        refId = "A";
        interval = "1m";
        legendFormat = "{{instance}}";
      }
    ];
    fieldConfig.defaults = {
      unit = "percent";
      min = 0;
      max = 100;
      custom = {
        lineWidth = 1;
        fillOpacity = 0;
        spanNulls = true;
      };
    };
    options = {
      legend = {
        displayMode = "table";
        placement = "right";
        calcs = ["lastNotNull" "max"];
      };
      tooltip.mode = "multi";
      tooltip.sort = "desc";
    };
  };

  fsSel = ''fstype!~"tmpfs|ramfs|squashfs|overlay|devtmpfs|fuse.*"'';

  fleet = {
    uid = "fleet-health";
    title = "Fleet health";
    tags = ["nix" "problems-only"];
    schemaVersion = 39;
    refresh = "1m";
    time = {
      from = "now-6h";
      to = "now";
    };
    panels = [
      (stat {
        id = 1;
        title = "Hosts up";
        ds = prom;
        expr = ''count(up{job="node"} == 1)'';
        grid = pos 0 0 6 3;
        invert = true;
      })
      (stat {
        id = 2;
        title = "Hosts down";
        ds = prom;
        expr = ''count(up{job="node"} == 0) or vector(0)'';
        grid = pos 6 0 6 3;
      })
      (stat {
        id = 3;
        title = "Failed units";
        ds = prom;
        expr = ''count(node_systemd_unit_state{state="failed"} == 1) or vector(0)'';
        grid = pos 12 0 6 3;
      })
      (stat {
        id = 4;
        title = "Log pipeline up";
        ds = prom;
        expr = ''min(up{job=~"loki|vector"})'';
        grid = pos 18 0 6 3;
        invert = true;
      })
      (usage {
        id = 5;
        title = "CPU usage (%)";
        expr = ''100 * (1 - avg by (instance) (rate(node_cpu_seconds_total{mode="idle", job=~"node|proxmox-node"} [5m])))'';
        grid = pos 0 3 12 9;
      })
      (usage {
        id = 6;
        title = "RAM usage (%)";
        expr = ''100 * (1 - node_memory_MemAvailable_bytes{job=~"node|proxmox-node"} / node_memory_MemTotal_bytes{job=~"node|proxmox-node"})'';
        grid = pos 12 3 12 9;
      })
      (problems {
        id = 10;
        title = "Hosts down";
        ds = prom;
        expr = ''up{job="node"} == 0'';
        grid = pos 0 12 12 6;
      })
      (problems {
        id = 11;
        title = "Failed systemd units";
        ds = prom;
        expr = ''node_systemd_unit_state{state="failed"} == 1'';
        grid = pos 12 12 12 6;
      })
      (problems {
        id = 12;
        title = "Disks over 85% full (%)";
        ds = prom;
        unit = "percent";
        expr = ''100 - 100 * node_filesystem_avail_bytes{${fsSel}} / node_filesystem_size_bytes{${fsSel}} > 85'';
        grid = pos 0 18 12 6;
      })
      (problems {
        id = 13;
        title = "Memory over 90% used (%)";
        ds = prom;
        unit = "percent";
        expr = ''100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes) > 90'';
        grid = pos 12 18 12 6;
      })
      (problems {
        id = 14;
        title = "Load over 2x the cores (5m)";
        ds = prom;
        expr = ''node_load5 / count by (instance) (node_cpu_seconds_total{mode="idle"}) > 2'';
        grid = pos 0 24 12 6;
      })
      (problems {
        id = 15;
        title = "Other scrape targets down";
        ds = prom;
        # The desktop (OpenLinkHub, nvidia-smi, strata, llama-cpp...) is on and off.
        expr = ''up{job!="node", instance!~"${site.ip.openlinkhub}:.*"} == 0'';
        grid = pos 12 24 12 6;
      })
    ];
  };

  errSel = ''host=~"$host", level=~"emerg|alert|crit|err"'';
  # Apps that log everything to stderr (authentik) get journald priority err even
  # for their own info/debug/warning lines; the JSON says what they really are.
  notInfo = ''!~ `"level": ?"(info|debug|trace|notice|warn|warning)"` '';

  logs = {
    id,
    title,
    expr,
    grid,
  }: {
    inherit id title;
    gridPos = grid;
    type = "logs";
    datasource = loki;
    targets = [
      {
        inherit expr;
        refId = "A";
      }
    ];
    options = {
      showTime = true;
      wrapLogMessage = true;
      sortOrder = "Descending";
      enableLogDetails = true;
    };
  };

  errors = {
    uid = "important-errors";
    title = "Important errors";
    tags = ["nix" "problems-only"];
    schemaVersion = 39;
    refresh = "1m";
    time = {
      from = "now-6h";
      to = "now";
    };
    templating.list = [
      {
        name = "host";
        label = "Host";
        type = "custom";
        multi = true;
        includeAll = true;
        allValue = ".+";
        query = builtins.concatStringsSep "," hosts;
        current = {
          text = ["All"];
          value = ["$__all"];
        };
      }
    ];
    panels = [
      {
        id = 1;
        title = "Errors per host";
        type = "timeseries";
        datasource = loki;
        gridPos = pos 0 0 16 8;
        targets = [
          {
            expr = ''sum by (host) (count_over_time({${errSel}} ${notInfo}[$__interval]))'';
            refId = "A";
          }
        ];
        fieldConfig.defaults = {
          custom = {
            drawStyle = "bars";
            stacking.mode = "normal";
            fillOpacity = 80;
          };
          noValue = noProblems;
        };
      }
      {
        id = 2;
        title = "Errors in the range, by host";
        type = "table";
        datasource = loki;
        gridPos = pos 16 0 8 8;
        targets = [
          {
            expr = ''sum by (host) (count_over_time({${errSel}} ${notInfo}[$__range]))'';
            refId = "A";
            instant = true;
            queryType = "instant";
          }
        ];
        transformations = [hideColumns];
        fieldConfig.defaults.noValue = noProblems;
      }
      (logs {
        id = 3;
        title = "Errors (journald priority err and above)";
        expr = ''{${errSel}} ${notInfo}'';
        grid = pos 0 8 24 10;
      })
      (logs {
        id = 4;
        title = "Failed units, OOM kills and crashes";
        expr = ''{host=~"$host", source="journald", unit=~"init.scope|kernel|systemd-coredump.*|systemd-oomd.service"} |~ "Failed with result|entered failed state|Failed to start|Out of memory|oom-kill|Killed process|segfault|dumped core"'';
        grid = pos 0 18 24 8;
      })
      (logs {
        id = 5;
        title = "ERROR / FATAL / PANIC in log files and Docker";
        expr = ''{host=~"$host", source=~"file|docker"} |~ `\b(ERROR|FATAL|PANIC|CRITICAL)\b` !~ `Cannot preload the ULP manifest`'';
        grid = pos 0 26 24 8;
      })
    ];
  };

  dir = pkgs.linkFarm "grafana-dashboards" [
    {
      name = "fleet-health.json";
      path = pkgs.writeText "fleet-health.json" (builtins.toJSON fleet);
    }
    {
      name = "important-errors.json";
      path = pkgs.writeText "important-errors.json" (builtins.toJSON errors);
    }
  ];
in {
  services.grafana.provision.dashboards.settings = {
    apiVersion = 1;
    providers = [
      {
        name = "nix";
        folder = "Homelab";
        type = "file";
        allowUiUpdates = false;
        options.path = dir;
      }
    ];
  };
}
