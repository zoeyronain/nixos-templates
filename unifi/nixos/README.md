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

1. In CT 104's controller, **Forget** every device. They reset and wait for adoption.
2. Stop CT 104 and keep it from starting: `pct stop 104; pct set 104 --onboot 0`.
3. From this repo:
   ```fish
   env CORES=2 MEMORY=4096 DISK=16 START=1 scripts/install-lxc.sh unifi 822
   ```
4. Open the UI, run the setup wizard, adopt the devices.

The network keeps forwarding traffic while no controller is running.

## Checks

```bash
systemctl is-active unifi          # mongod runs inside unifi.service
ss -tlnup | grep -E ':(8443|8080|6789|3478|10001)\b'
curl -sk https://127.0.0.1:8443/status     # {"meta":{"rc":"ok","up":true,...}}
sudo firewall-cmd --list-rich-rules
```
