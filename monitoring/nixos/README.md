# monitoring — NixOS + Home Manager (Prometheus + Grafana + PVE exporter + Orb)

Replaces three community-script CTs: 101 `prometheus` (<monitoring-ip>), 107 `grafana` (.157)
and 110 `prometheus-pve-exporter` (.62). Runs as CT 803 and keeps Prometheus's IP, **<monitoring-ip>**.

```
flake.nix                        nixos-26.11 + home-manager release-26.11, host `monitoring`
hosts/monitoring/                base system, admin user, sshd; Proxmox LXC (CT 803)
modules/prometheus.nix           Prometheus :9090 (OTLP + remote-write receivers), scrape config,
                                 prometheus-pve-exporter on 127.0.0.1:9221 (nixpkgs)
                                 alertmanager on 127.0.0.1:9093, e-mail and telegram alerts setup for sudden swap usage and rclone errors detected.
modules/*-alerts.yml             more alert rules: the builder falling behind, any failed service on any
                                 host, the rented standby server with its copies and backups, and hosts that stop taking
                                 updates (from comin, port 4243). Tests next to them:
                                 promtool test rules <file>.test.yml
modules/grafana.nix              Grafana :3000, recording rules on
modules/orb.nix                  Orb sensor (orb.net), user orb, state in /var/lib/orb;
                                 7443/tcp+udp + mDNS 5353/udp from the LAN
pkgs/orb.nix                     Orb from its official .deb (binary only, unfree), version pinned
home/default.nix                 Home Manager: zsh, starship, git, prom*/pve*/graf* aliases
scripts/migrate-monitoring.sh    copies TSDB, grafana.db/plugins and secrets out of the stopped old CTs
```

Grafana moves from `<grafana-old-ip>:3000` to `<monitoring-ip>:3000`.

## Orb
Replaces community-script CT 121 `orb`. Orb ships binaries only, so `pkgs/orb.nix` unpacks
the official `.deb` and patches the binary; updates are a `version` + `hash` bump (see the
comment in that file) instead of Debian's `orb-update.timer`.

After the first deploy, link the sensor to the Orb account once:

```
sudo -u orb -H orb link
```

Open the printed URL and sign in. Then stop CT 121 and remove its old sensor in the Orb app.

## Secrets never enter the Nix store
In `/var/lib/secrets` (root 0600), handed to the services with systemd `LoadCredential`:
- `pve.yml`: exporter config. It uses the read-only API token `pve-exporter@pve!prometheus` (role PVEAuditor on `/`, created 2026-12-03). The old CT 110 credentials no longer worked. The migration script copies that old file, so after a fresh migration rewrite `pve.yml` with a valid token.
- `prometheus-uptime-password`: Uptime Kuma metrics key.
- `standby-metrics-token`: reads the metrics of the rented standby server and nothing else. Write it with `scripts/standby-token.sh`. Without the file the scrape job and its alerts are left out.
- `grafana-secret-key`: encrypts datasource secrets in grafana.db.

Each service stays inactive until its file exists.

## New container
Build `.#nixosConfigurations.monitoring.config.system.build.tarball` and upload it as a fresh
template. Create the CT (unprivileged, nesting=1), `rsync` this flake into `/etc/nixos`, then stop
the old CTs and run `./scripts/migrate-monitoring.sh 803`.

## authentik Agent

SSH login with an authentik account (`common/modules/authentik-agent.nix`; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
