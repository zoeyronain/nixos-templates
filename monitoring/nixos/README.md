# monitoring — NixOS + Home Manager (Prometheus + Grafana + PVE exporter)

Replaces three community-script CTs: 101 `prometheus` (<monitoring-ip>), 107 `grafana` (.157)
and 110 `prometheus-pve-exporter` (.62). Runs as CT 803 and keeps Prometheus's IP, **<monitoring-ip>**.

```
flake.nix                        nixos-26.11 + home-manager release-26.11, host `monitoring`
hosts/monitoring/                base system, admin user, sshd; Proxmox LXC (CT 803)
modules/prometheus.nix           Prometheus :9090 (OTLP + remote-write receivers), scrape config,
                                 prometheus-pve-exporter on 127.0.0.1:9221 (nixpkgs)
                                 alertmanager on 127.0.0.1:9093, e-mail and telegram alerts setup for sudden swap usage and rclone errors detected.
modules/grafana.nix              Grafana :3000, recording rules on
home/default.nix                 Home Manager: zsh, starship, git, prom*/pve*/graf* aliases
scripts/migrate-monitoring.sh    copies TSDB, grafana.db/plugins and secrets out of the stopped old CTs
```

Grafana moves from `<grafana-old-ip>:3000` to `<monitoring-ip>:3000`.

## Secrets never enter the Nix store
In `/var/lib/secrets` (root 0600), handed to the services with systemd `LoadCredential`:
- `pve.yml`: exporter config. It uses the read-only API token `pve-exporter@pve!prometheus` (role PVEAuditor on `/`, created 2026-12-03). The old CT 110 credentials no longer worked. The migration script copies that old file, so after a fresh migration rewrite `pve.yml` with a valid token.
- `prometheus-uptime-password`: Uptime Kuma metrics key.
- `grafana-secret-key`: encrypts datasource secrets in grafana.db.

Each service stays inactive until its file exists.

## New container
Build `.#nixosConfigurations.monitoring.config.system.build.tarball` and upload it as a fresh
template. Create the CT (unprivileged, nesting=1), `rsync` this flake into `/etc/nixos`, then stop
the old CTs and run `./scripts/migrate-monitoring.sh 803`.
