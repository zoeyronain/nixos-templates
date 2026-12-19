# unifi — NixOS + Home Manager

UniFi Network Application (the controller) in a Proxmox LXC. It replaces CT 104
(UniFi OS Server, community script) completely: a fresh install, nothing migrated.

```
flake.nix               nixos-26.11 + home-manager release-26.11, host `unifi`
hosts/unifi/            base system, admin user, sshd; Proxmox LXC (CT 822, <unifi-ip>)
modules/unifi.nix       services.unifi (unifi 10.6.111, mongodb-ce 8.3.17), LAN-only ports
modules/gitops.nix      comin (follows `built`), sops-nix
modules/firewall.nix    firewalld, same in every template
home/default.nix        Home Manager: zsh, starship, git, u* aliases
```

## Access (LAN only)

| Where | What |
|---|---|
| `https://<unifi-ip>:8443` | UI directly (self-signed cert) |
| `https://unifi.<lab-domain>` | edge vhost in nixos-site, `allow` LAN / `deny all` |

Ports, all from `site.lan.cidr` only: 8443/tcp UI, 8080/tcp device inform,
6789/tcp speed test, 3478/udp STUN, 10001/udp discovery. Remote access goes
through Twingate.

Data: `/var/lib/unifi` (controller + MongoDB). Use the controller's own
auto-backup (Settings → System → Backups) for configuration backups.

## Install (replacing CT 104)

The only UniFi device is one switch. It is **not** forgotten (that factory-resets it
and drops any VLANs/port profiles); it keeps switching on its current config while
no controller runs, and the new controller takes it over with Advanced Adoption.

Before you start: `scripts/age-keys.sh unifi` has run and `secrets/nix-access-tokens`
exists (install-lxc stops without the host's age key).

1. In CT 104's controller, write down Settings → System → Advanced → **Device
   Authentication** (SSH user + password) and any VLANs / port profiles.
2. On pve: `pct stop 104; pct set 104 --onboot 0`.
3. From this repo (fish; unlocks the vault itself):
   ```fish
   env CORES=2 MEMORY=4096 DISK=16 scripts/install-lxc.fish --start unifi 822
   ```
4. Open `https://<unifi-ip>:8443` and run the setup wizard. Signing in with a UI
   account there links the controller to unifi.ui.com (remote management), like
   the old server; skip it to stay local only. Recreate any VLANs from step 1.
5. The switch shows as *Managed by Other*: **Advanced Adoption** with the SSH
   credentials from step 1. If it does not show up, SSH to it and run
   `set-inform http://<unifi-ip>:8080/inform`, then adopt.
6. When it is adopted and works, CT 104 can be deleted.

Rollback: `pct stop 822` and `pct start 104`.

## Checks

```bash
systemctl is-active unifi          # mongod runs inside unifi.service
ss -tlnup | grep -E ':(8443|8080|6789|3478|10001)\b'
curl -sk https://127.0.0.1:8443/status     # {"meta":{"rc":"ok","up":true,...}}
sudo firewall-cmd --list-rich-rules
```

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
