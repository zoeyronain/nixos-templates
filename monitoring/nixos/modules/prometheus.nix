# Prometheus + Proxmox VE exporter (replaces CT 101 "prometheus" and
# CT 110 "prometheus-pve-exporter").
#
# prometheus.yml is the old /etc/prometheus/prometheus.yml with these changes:
#   - the `pve` job scrapes the local exporter (it pointed at <pve-ip>:9221,
#     where nothing listens; the exporter really ran on CT 110 at .62:9221);
#   - the dead hytale, pumpkin, Hardcore and proxy jobs are gone;
#   - the `nextcloud` job scrapes a local nextcloud-exporter (it pointed at
#     <pve-exporter-old-ip>:9205, where no exporter ever ran);
#   - the uptime basic-auth password is read from a file instead of inline.
# Data: the old /var/lib/prometheus TSDB lives in /var/lib/prometheus2/data.
#
# Secrets (root-managed, never in the Nix store), see scripts/migrate-monitoring.sh:
#   /var/lib/secrets/pve.yml                    pve_exporter config (PVE user/password)
#   /var/lib/secrets/prometheus-uptime-password Uptime Kuma /metrics API key (LoadCredential)
#   /var/lib/secrets/nextcloud-serverinfo-token Nextcloud serverinfo app token (LoadCredential)
{ site, ... }:
let
  pveConfig = "/var/lib/secrets/pve.yml";
  uptimePassword = "/var/lib/secrets/prometheus-uptime-password";
  nextcloudToken = "/var/lib/secrets/nextcloud-serverinfo-token";
in
{
  services.prometheus = {
    enable = true;
    listenAddress = "0.0.0.0";
    port = 9090;
    retentionTime = "15d"; # Prometheus default, same as before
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

      scrape_configs:
    
        - job_name: 'llama-cpp'
          metrics_path: /metrics
          static_configs:
            - targets:
                - qwen3-coder-fast
                - swift-inkling-2-64k
                - qwen3-coder-hq
          relabel_configs:
            # Pass target string as ?model=<alias>
            - source_labels: [__address__]
              target_label: __param_model
            # Expose clean model label on time series
            - source_labels: [__param_model]
              target_label: model
            # Route actual HTTP scrape to llama-server on 8081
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

        - job_name: "Vanilla"
          static_configs:
            - targets: ["${site.ip.amp-old}:9100"]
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

    # Proxmox VE exporter from nixpkgs (prometheus-pve-exporter, built from the
    # upstream github.com/prometheus-pve/prometheus-pve-exporter release).
    # Only the local Prometheus scrapes it.
    exporters.pve = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9221;
      configFile = pveConfig; # loaded via systemd LoadCredential at runtime
    };

    # Nextcloud serverinfo exporter (xperimental/nextcloud-exporter). Uses the
    # public name because nextcloud.<lab-domain> is Nextcloud's only trusted domain.
    exporters.nextcloud = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9205;
      url = "https://nextcloud.${site.domain.lab}";
      timeout = "30s"; # serverinfo is slow on a big instance
      # systemd credential, loaded from nextcloudToken below
      tokenFile = "/run/credentials/prometheus-nextcloud-exporter.service/token";
    };
  };

  systemd.services.prometheus-nextcloud-exporter = {
    unitConfig.ConditionPathExists = nextcloudToken;
    serviceConfig.LoadCredential = [ "token:${nextcloudToken}" ];
  };

  systemd.services.prometheus-pve-exporter.unitConfig.ConditionPathExists = pveConfig;

  # Secrets stay root:root 0600 in /var/lib/secrets; systemd hands the service
  # a private copy under /run/credentials/prometheus.service/.
  systemd.services.prometheus = {
    unitConfig.ConditionPathExists = uptimePassword;
    serviceConfig.LoadCredential = [ "uptime-password:${uptimePassword}" ];
  };

  systemd.tmpfiles.rules = [ "d /var/lib/secrets 0700 root root -" ];

  networking.firewall.allowedTCPPorts = [ 9090 ];
}
