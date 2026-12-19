# pihole — NixOS + Home Manager (backup DNS: Pi-hole FTL + web)

The LAN's **backup** DNS resolver with ad blocking. **Technitium (CT 808, <technitium-ip>) is the
primary.** Runs as CT 814 at **<pihole-ip>** (tag `mcp-managed`), replacing the community-script
Pi-hole on CT 116 since 2026-12-04.

```
flake.nix                  nixos-26.11 + home-manager release-26.11, host `pihole`
hosts/pihole/              base system, admin user, sshd; Proxmox LXC (CT 814)
modules/pihole.nix         services.pihole-ftl + pihole-web + pihole exporter, password init
home/default.nix           Home Manager: zsh, starship, git, ph* aliases
scripts/migrate-pihole.sh  create CT 814 / copy gravity.db / cut over from CT 116 (done)
```

## Using it
- **DNS:** `<pihole-ip>`, port 53, UDP and TCP (bound to eth0).
- **Web UI:** <http://<pihole-ip>/admin>, LAN only. The password is in `/var/lib/secrets/pihole.env`
  on the CT, generated on first boot (run the `phpw` alias). CT 116's old password does not carry over.
- **Metrics:** `pihole-exporter` on :9617 (job `pihole` in `../../monitoring`), same address as before.
- Aliases: `phl` (FTL log), `phr` (restart), `pht` (test resolve + block), `phg` (rebuild gravity),
  `rebuild`.

## What is where
- **Nix (`modules/pihole.nix`)**: upstreams (1.1.1.1, 1.0.0.1, OpenDNS), BIND on eth0, rate limit
  1500, no DHCP/NTP, web headers and 1-week sessions, `edns-packet-max=1232`, and the four
  adlists (StevenBlack, hagezi pro, r0xd4n3t, oisd big; the same as Technitium's). `pihole.toml` is
  read-only: change settings here and rebuild, not in the web UI.
- **`/var/lib/pihole/gravity.db`** (copied from CT 116, edited in the web UI): the allowlist and deny
  regexes, the groups and their clients. The **Homelab** group has no adlists, so its clients (by MAC)
  are not blocked; everyone else is in Default. Back up this file if you change them.
- **Query history** starts fresh (90 days kept). CT 116's 879 MB `pihole-FTL.db` stays on CT 116.

## Deploy
```sh
rsync -a --delete --rsync-path='sudo rsync' --chown=root:root ./ zastra@<pihole-ip>:/etc/nixos/
ssh zastra@<pihole-ip> sudo nixos-rebuild switch --flake /etc/nixos#pihole
```

## Migration (done 2026-12-04)
`./scripts/migrate-pihole.sh create` (template upload, CT 814 on the temporary .61), `data`
(gravity.db), `cutover` (CT 116 shut down with onboot=0, CT 814 moved to .162). CT 116 is kept,
stopped; it's not in 800–899, so delete it by hand when you're sure.
Rollback: `pct stop 814; pct set 814 --onboot 0; pct set 116 --onboot 1; pct start 116`.

Not carried over: CT 116's unbound (installed but not an upstream), and CT 106 (another Pi-hole at
.73, idle: 3 queries a day from .39). Hosts that list .162 as a nameserver (VM 117, CT 100 PBS, the
stopped CTs 111/127/142) keep working unchanged.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
