# Prometheus + Proxmox VE exporter + Alertmanager (replaces CT 101 "prometheus" and
# CT 110 "prometheus-pve-exporter").
#
# Secrets (root-managed, never in the Nix store):
#   /var/lib/secrets/pve.yml                       pve_exporter config (PVE user/password)
#   /var/lib/secrets/prometheus-uptime-password    Uptime Kuma /metrics API key (LoadCredential)
#   /var/lib/secrets/nextcloud-serverinfo-token    Nextcloud serverinfo app token (LoadCredential)
#   /var/lib/secrets/alertmanager-telegram-token   Telegram BotFather token (LoadCredential)
#   /var/lib/secrets/alertmanager-smtp-password    SMTP password for Alertmanager email (LoadCredential)
#   /var/lib/secrets/standby-metrics-token         read-only token for the standby server (LoadCredential;
#                                                  written by scripts/standby-token.sh, no job without it)
{
  lib,
  pkgs,
  site,
  ...
}: let
  # Every NixOS host (node-exporter.nix); monitoring scrapes itself.
  nodeHosts = [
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
  # One target per host on the given port.
  hostJob = job_name: port: {
    inherit job_name;
    static_configs =
      [
        {
          targets = ["127.0.0.1:${port}"];
          labels.instance = "monitoring";
        }
      ]
      ++ map (n: {
        targets = ["${site.ip.${n}}:${port}"];
        labels.instance = n;
      })
      nodeHosts;
  };
  nodeJob = hostJob "node" "9101";
  cominJob = hostJob "comin" "4243";
  pveConfig = "/var/lib/secrets/pve.yml";
  uptimePassword = "/var/lib/secrets/prometheus-uptime-password";
  nextcloudToken = "/var/lib/secrets/nextcloud-serverinfo-token";
  telegramTokenFile = "/var/lib/secrets/alertmanager-telegram-token";
  smtpPasswordFile = "/var/lib/secrets/alertmanager-smtp-password";
  telegramChatIdFile = "/var/lib/secrets/alertmanager-telegram-channel";

  # The rented standby server (talos-nixidy, env/standby.nix): kube-state-metrics there, read through the
  # cluster's Kubernetes API, which only lets home in. So the server needs no open port for it.
  standbyToken = "/var/lib/secrets/standby-metrics-token";
  haveStandby = builtins.pathExists ../secrets/standby-metrics-token;
  standbyJob = {
    job_name = "standby";
    scheme = "https";
    scrape_interval = "60s";
    scrape_timeout = "20s";
    metrics_path = "/api/v1/namespaces/kube-state-metrics/services/kube-state-metrics:http/proxy/metrics";
    authorization.credentials_file = "/run/credentials/prometheus.service/standby-token";
    tls_config.ca_file = "${site.standby.kubernetesCa}";
    static_configs = [
      {
        targets = ["${site.standby.address}:6443"];
        labels.instance = "standby";
      }
    ];
    # Only what standby-alerts.yml uses: this container is small.
    metric_relabel_configs = [
      {
        source_labels = ["__name__"];
        regex = lib.concatStringsSep "|" [
          "argocd_application_info"
          "kube_cronjob_(created|spec_suspend|status_last_successful_time)"
          "kube_daemonset_status_number_unavailable"
          "kube_deployment_(spec_replicas|status_replicas_available)"
          "kube_statefulset_(replicas|status_replicas_ready)"
        ];
        action = "keep";
      }
    ];
  };

  proxmoxRcloneRules = pkgs.writeText "proxmox-rclone-alerts.yml" ''
    groups:
      - name: proxmox-and-rclone-alerts
        rules:
          - alert: RcloneVfsErroredFiles
            expr: rclone_vfs_cache_errored_files > 0
            for: 5m
            labels:
              severity: warning
            annotations:
              summary: "Rclone VFS cache has {{ $value }} errored file(s) on {{ $labels.instance }}"
              description: "Rclone VFS upload errors detected for more than 5 minutes on {{ $labels.instance }}. Check rclone logs or remote API quota."

          - alert: ProxmoxHostSwapHigh
            expr: (node_memory_SwapTotal_bytes - node_memory_SwapFree_bytes) > 1073741824
            for: 10m
            labels:
              severity: warning
            annotations:
              summary: "Proxmox host {{ $labels.instance }} swap usage > 1 GiB"
              description: "Swap used on {{ $labels.instance }} is {{ $value | humanize1024 }}B (threshold: 1 GiB). Check proxmox_lxc_swap_bytes and proxmox_process_swap_bytes."
  '';
in {
  services.prometheus = {
    enable = true;
    listenAddress = "0.0.0.0";
    port = 9090;
    retentionTime = "15d";
    extraFlags = [
      "--web.enable-otlp-receiver"
      "--web.enable-remote-write-receiver"
    ];
    # The password_file doesn't exist at build time.
    checkConfig = "syntax-only";

    # Raw YAML because the top-level `otlp:` block has no module option.
    configText = ''
      global:
        scrape_interval: 15s
        evaluation_interval: 15s

      rule_files:
        - ${proxmoxRcloneRules}
        - ${./builder-alerts.yml}
        - ${./host-update-alerts.yml}
        - ${./host-service-alerts.yml}
        ${lib.optionalString haveStandby "- ${./standby-alerts.yml}"}

      alerting:
        alertmanagers:
          - static_configs:
              - targets: ["127.0.0.1:9093"]

      scrape_configs:
        - job_name: 'llama-cpp'
          metrics_path: /metrics
          static_configs:
            - targets:
                - qwen3-coder-fast
                - swift-inkling-2-64k
                - qwen3-coder-hq
          relabel_configs:
            # 1. MUST come first: copy alias from targets into ?model=<alias>
            - source_labels: [__address__]
              target_label: __param_model
            # 2. Preserve clean model label on metrics
            - source_labels: [__param_model]
              target_label: model
            # 3. MUST come last: point actual scrape to host:8081
            - target_label: __address__
              replacement: ${site.ip.openlinkhub}:8081

        - job_name: 'strata'
          metrics_path: /metrics
          static_configs:
            - targets: ['${site.ip.openlinkhub}:8080']

        - job_name: 'rclone-b2'
          scrape_interval: 15s
          static_configs:
            - targets: ['${site.ip.pve}:5572']
              labels:
                instance: 'pve'
                remote: 'b2'

        - job_name: 'proxmox-node'
          scrape_interval: 15s
          static_configs:
            - targets: ['${site.ip.pve}:9100']
              labels:
                instance: 'pve'

        - job_name: "prometheus"
          static_configs:
            - targets: ["localhost:9090"]
              labels:
                app: "prometheus"

        # Log pipeline health (logs.nix)
        - job_name: "loki"
          static_configs:
            - targets: ["127.0.0.1:3100"]

        - job_name: "vector"
          static_configs:
            - targets: ["127.0.0.1:9598"]

        # Host metrics from node-exporter.nix (one-line JSON, which is also YAML)
        - ${builtins.toJSON nodeJob}

        # Deployment state from comin (gitops.nix), for host-update-alerts.yml
        - ${builtins.toJSON cominJob}

        ${lib.optionalString haveStandby "- ${builtins.toJSON standbyJob}"}

        - job_name: "Vanilla"
          static_configs:
            - targets: ["${site.ip.amp}:9100"]
              labels:
                instance: "vanilla.${site.domain.mc}"

        - job_name: "pve"
          metrics_path: /pve
          params:
            target: ["${site.ip.pve}"]
          static_configs:
            - targets: ["127.0.0.1:9221"]

        - job_name: "nextcloud"
          scrape_interval: 90s
          static_configs:
            - targets: ["127.0.0.1:9205"] # local nextcloud-exporter

        - job_name: "authentik"
          scrape_interval: 90s
          static_configs:
            - targets: ["${site.ip.authentik}:9300"]

        - job_name: "pihole"
          scrape_interval: 90s
          static_configs:
            - targets: ["${site.ip.pihole}:9617"] # Pi-hole CT 814 (backup DNS)

        - job_name: "uptime"
          scrape_interval: 30s
          scheme: https
          static_configs:
            - targets: ["uptime.${site.domain.lab}"]
          basic_auth:
            # systemd credential, loaded from ${uptimePassword}
            password_file: /run/credentials/prometheus.service/uptime-password

        - job_name: "OpenLinkHub"
          scrape_interval: 5s
          scheme: http
          metrics_path: /api/metrics
          static_configs:
            - targets: ["${site.ip.openlinkhub}:27003"]

        - job_name: "nvidia-smi"
          scrape_interval: 5s
          scheme: http
          metrics_path: /metrics
          static_configs:
            - targets: ["${site.ip.openlinkhub}:9835"]

        - job_name: "zensmu"
          scrape_interval: 5s
          static_configs:
            - targets: ["${site.ip.openlinkhub}:9452"]

      otlp:
        keep_identifying_resource_attributes: true
        promote_resource_attributes:
          - service.instance.id
          - service.name
          - service.namespace
          - service.version
          - cloud.availability_zone
          - cloud.region
          - container.name
          - deployment.environment
          - deployment.environment.name
          - k8s.cluster.name
          - k8s.container.name
          - k8s.cronjob.name
          - k8s.daemonset.name
          - k8s.deployment.name
          - k8s.job.name
          - k8s.namespace.name
          - k8s.pod.name
          - k8s.replicaset.name
          - k8s.statefulset.name
    '';

    exporters.pve = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9221;
      configFile = pveConfig;
    };

    exporters.nextcloud = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9205;
      url = "https://nextcloud.${site.domain.lab}";
      timeout = "30s";
      tokenFile = "/run/credentials/prometheus-nextcloud-exporter.service/token";
    };

    alertmanager = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9093;
      # Skip build-time validation since /run/credentials/* only exists at runtime
      checkConfig = false;

      configuration = {
        global = {
          resolve_timeout = "5m";
          smtp_smarthost = "${site.mailtrap.host}:${site.mailtrap.port}"; # Adjust to your SMTP host:port
          smtp_from = "${site.mailtrap.from}";
          smtp_auth_username = "${site.mailtrap.user}";
          smtp_auth_password_file = "/run/credentials/alertmanager.service/smtp-password";
          smtp_require_tls = true;
        };

        route = {
          receiver = "telegram-and-email";
          group_by = ["alertname" "instance"];
          group_wait = "30s";
          group_interval = "5m";
          repeat_interval = "4h";
        };

        receivers = [
          {
            name = "telegram-and-email";

            telegram_configs = [
              {
                bot_token_file = "/run/credentials/alertmanager.service/telegram-token";
                chat_id_file = "/run/credentials/alertmanager.service/telegram-channel";
                parse_mode = "HTML";
                send_resolved = true;
                message = ''
                  <b>[{{ .Status | toUpper }}{{ if eq .Status "firing" }}:{{ .Alerts.Firing | len }}{{ end }}] {{ .CommonLabels.alertname }}</b>
                  {{ range .Alerts -}}
                  • <b>{{ .Labels.instance }}</b>: {{ .Annotations.summary }}
                  {{ .Annotations.description }}
                  {{ end -}}
                '';
              }
            ];

            email_configs = [
              {
                to = "${site.email.personalMail}"; # Replace with your destination email address
                send_resolved = true;
                headers = {
                  Subject = ''[{{ .Status | toUpper }}] {{ .CommonLabels.alertname }} ({{ .CommonLabels.instance }})'';
                };
              }
            ];
          }
        ];
      };
    };
  };

  systemd.services.prometheus-nextcloud-exporter = {
    unitConfig.ConditionPathExists = nextcloudToken;
    serviceConfig.LoadCredential = ["token:${nextcloudToken}"];
  };

  systemd.services.prometheus-pve-exporter.unitConfig.ConditionPathExists = pveConfig;

  systemd.services.prometheus = {
    unitConfig.ConditionPathExists = uptimePassword;
    serviceConfig.LoadCredential =
      ["uptime-password:${uptimePassword}"]
      ++ lib.optional haveStandby "standby-token:${standbyToken}";
  };

  systemd.services.alertmanager = {
    unitConfig.ConditionPathExists = [
      telegramTokenFile
      smtpPasswordFile
      telegramChatIdFile
    ];
    serviceConfig.LoadCredential = [
      "telegram-token:${telegramTokenFile}"
      "smtp-password:${smtpPasswordFile}"
      "telegram-channel:${telegramChatIdFile}"
    ];
  };

  systemd.tmpfiles.rules = ["d /var/lib/secrets 0700 root root -"];

  # LAN only: Grafana is on this host, and the receivers above accept pushed metrics.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [9090];
    }
  ];
}
