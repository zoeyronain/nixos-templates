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

Devices are **not** forgotten: forgetting factory-resets them (APs lose their SSIDs,
switches their VLANs, a UniFi gateway its LAN). Instead they keep running on their
current config while the new controller takes them over one at a time, and until a
device is adopted here, starting CT 104 again gets it back.

Before you start:
- `scripts/age-keys.sh unifi` has run and `secrets/nix-access-tokens` exists
  (install-lxc stops without the host's age key).
- The admin machine is **wired**: Wi-Fi may blip while APs are re-provisioned.
- The gateway: a UniFi OS console (e.g. a Dream Machine) runs its own controller and
  cannot be adopted here; leave it alone. Any other UniFi gateway goes last.

1. In CT 104's controller, write down (or screenshot):
   - Settings → System → Advanced → **Device Authentication** (SSH user + password),
   - every network/VLAN and every WiFi network (name, password, VLAN, band settings).
2. On pve: `pct stop 104; pct set 104 --onboot 0`. Devices keep forwarding traffic.
3. From this repo (fish; unlocks the vault itself):
   ```fish
   env CORES=2 MEMORY=4096 DISK=16 scripts/install-lxc.fish --start unifi 822
   ```
4. Open `https://<unifi-ip>:8443`, run the setup wizard, then recreate the networks
   and WiFi networks from step 1 **before** adopting anything.
5. Adopt one device at a time (switches, then APs, gateway last). Devices show as
   *Managed by Other*: use **Advanced Adoption** with the SSH credentials from step 1.
   A device that does not show up: SSH to it with those credentials and run
   `set-inform http://<unifi-ip>:8080/inform`, then adopt.
6. When everything is adopted and works, CT 104 can be deleted.

Rollback: `pct stop 822` and `pct start 104`; devices not yet adopted by 822 are
still 104's.

## Checks

```bash
systemctl is-active unifi          # mongod runs inside unifi.service
ss -tlnup | grep -E ':(8443|8080|6789|3478|10001)\b'
curl -sk https://127.0.0.1:8443/status     # {"meta":{"rc":"ok","up":true,...}}
sudo firewall-cmd --list-rich-rules
```
