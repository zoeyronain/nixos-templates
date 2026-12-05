# Proxmox (pve) → Incus: migration runbook

Plan only: nothing here has been run. Inventory taken from pve on 2026-12-04. The target is the
`incus` VM on the desktop (libvirt domain `incus`, <incus-ip>): 12 vCPU, 32 GB RAM, a 931 GiB btrfs
pool on the WD SN770M, LAN profile `lan` (bridged to <lan-cidr>).

## 0. Decide what moves

### Limits
- **RAM:** the running guests have about 118 GB configured; the Incus VM has 32 GB. Size each instance
  with `limits.memory` and check `free -g` on the Incus host before each move.
- **Desktop uptime:** the Incus host lives on the desktop. Anything that must survive a desktop reboot
  or a GPU-driver crash should stay on pve until Incus runs on dedicated hardware.
- **Data on pve's `/mnt/10tb`:** it can't be reached from the desktop. Guests with `mp*` bind mounts keep
  their data on pve: immich (mp0 `/mnt/10tb/immich`) and media (five mounts).
- **Pool size:** the pool is 931 GiB. nextcloud (84 GB used) is the largest guest that fits.

### Per guest

| Guest | What | Plan |
|---|---|---|
| CT 120 trek, 125 bookstack, 175 bookorbit, 121 orb | Debian (community-scripts) | **move** (§2), start with 125 as the pilot |
| CT 108 elasticsearch, 133 mysql | Debian | **move** (§2); move mysql together with its client apps, or update their DB host |
| CT 815 thelounge, 810 nitter, 801 vaultwarden, 805 authentik, 804 nextcloud | NixOS templates | **move** (§3) |
| CT 814 pihole | NixOS, backup DNS | **move** (§3). Primary DNS (technitium) stays on pve, so the two DNS servers end up on different hosts |
| VM 813 fluxer | NixOS VM, 12 GB | **move** (§4) |
| CT 808 technitium, 802 edge, 806 twingate-connector | primary DNS, reverse proxy, remote access | **stay** while Incus is on the desktop |
| CT 803 monitoring, 807 uptimekuma, 800 pulse-relay | watch everything else | **stay**: keep them on a different host from what they monitor |
| CT 811 immich, 809 media | `/mnt/10tb` bind mounts, pve iGPU | **stay** (see "Limits") |
| CT 100 proxmox-backup-server | backs up pve | **stay**; Incus backups are covered in §6 |
| VM 145 amp.<mc-domain> | 36 GB RAM, 512 GB disk | **stay**: needs more RAM than the whole Incus VM |
| VM 117 old Fluxer; stopped CTs 104–107, 109–111, 116, 122, 123, 127, 129, 142, 199; VMs 113, 115, 119, 812 | superseded or off | **don't move** |

## 1. One-time preparation

On the Incus host (`ssh zastra@<incus-ip>`):
```sh
incus config trust add pve            # prints a one-time token; incus-migrate on pve asks for it
incus profile show lan                # eth0 bridged on br0; root comes from `default` (20 GiB)
```

On pve, as root:
1. Get the static `incus-migrate` binary. Use the same 7.0.x version as the server; it's the GitHub
   release asset `bin.linux.incus-migrate.x86_64`.
   ```sh
   install -m755 bin.linux.incus-migrate.x86_64 /usr/local/bin/incus-migrate
   ```
2. Make a staging directory on the big disk:
   ```sh
   mkdir -p /mnt/10tb/migrate
   ```

Before moving each guest, write down from `pct config <id>` / `qm config <id>`:
- cores and memory;
- `net0` (IP and gateway);
- `features` (nesting, keyctl);
- `mp*` bind mounts;
- `dev*` device passthrough (e.g. `/dev/dri`).

## 2. Debian/Ubuntu containers (community-scripts): vzdump → incus-migrate

Downtime is the dump plus the transfer, from stop until start.
```sh
# pve
pct stop <id>
vzdump <id> --mode stop --compress zstd --dumpdir /mnt/10tb/migrate
mkdir /mnt/10tb/migrate/<id>-rootfs
tar --numeric-owner --xattrs --acls -xpf /mnt/10tb/migrate/vzdump-lxc-<id>-*.tar.zst \
    -C /mnt/10tb/migrate/<id>-rootfs
grep -A4 eth0 /mnt/10tb/migrate/<id>-rootfs/etc/network/interfaces   # pve-written static IP: it stays
incus-migrate
```
The vzdump archive of an unprivileged CT stores the owners as the container sees them (root = 0),
which is what Incus expects. Incus shifts them to its own range on first start.

When `incus-migrate` asks:
- **server:** `https://<incus-ip>:8443`
- **authentication:** the trust token from §1
- **instance type:** container
- **name:** the guest's name
- **source:** `/mnt/10tb/migrate/<id>-rootfs`
- **profiles:** `default lan`
- **extra config:** `limits.cpu=<cores>`, `limits.memory=<mem>GiB`, and `security.nesting=true` if pve had
  `nesting=1`
- **Memory:** pve's size can be too small on Incus. Debian 13 CTs have a RAM-backed `/tmp`
  (tmpfs), and it counts toward `limits.memory`. bookorbit was OOM-killed mid-upload at 1 GiB (large
  PDFs buffered in RAM plus uploads staged in `/tmp`), and the browser showed "network error". It
  now has 4 GiB. Check `journalctl -u <svc> | grep oom-kill` after the first real use.
- **`keyctl=1` on pve:** nothing to set. LXC's default seccomp, which Proxmox uses, blocks
  `keyctl`; Incus's default profile doesn't (checked on 2026-12-04).
- **CTs that mount pve's NFS `/mnt/10tb` themselves** (bookorbit has it in `/etc/fstab`): an
  unprivileged Incus container can't mount NFS. The Incus host mounts it instead
  (`fileSystems."/mnt/10tb"` in `hosts/incus/default.nix`), and the CT gets a plain mount:
  ```sh
  incus config device add <name> tenTB disk source=/mnt/10tb path=/mnt/10tb
  incus start <name>
  incus exec <name> -- sed -i 's|^<pve-ip>:/mnt/10tb|#&|' /etc/fstab   # drop the in-CT NFS mount
  incus restart <name>
  ```
  No idmap is needed: the export is `all_squash` to 1000:1000, so writes land as 1000:1000 on pve,
  as they do now. Inside, files show as `nobody:nogroup`. This was tested from an unprivileged
  container on 2026-12-04: reads work and writes arrive on pve as 1000:1000.

Before the first start:
```sh
# Incus host
incus config device override <name> root size=<pve rootfs size>GiB   # if bigger than 20GiB
incus start <name>
incus exec <name> -- sh -c 'ip -br a; ls -ln / | head -3; systemctl --failed'
```

Then check the app on its usual IP.
- **Rollback:** `incus stop <name>` on the Incus host, then `pct start <id>` on pve.
- Keep the pve CT stopped, with `onboot` off, until you're sure. Then delete the dump and rootfs from
  `/mnt/10tb/migrate`.

## 3. NixOS template containers (8xx)

Same transfer as §2. The difference is networking. Today Proxmox gives each CT its IP from the host
side (`proxmoxLXC.manageNetwork = false`), and Incus won't do that on a bridged NIC. So each guest
takes over its own address first, while it is still on pve.

1. **On pve, before the move:** in `<name>/nixos/hosts/<name>/`:
   - set `proxmoxLXC.manageNetwork = true`;
   - declare the address the CT has now:
     ```nix
     networking.useNetworkd = true;
     systemd.network.networks."10-eth0" = {
       matchConfig.Name = "eth0";
       address = [ "<lan-prefix>.X/24" ];
       gateway = [ "<gateway-ip>" ];
       dns = [ "<technitium-ip>" ];
     };
     ```
   Deploy it the usual way (rsync the flake to `/etc/nixos`, then `rebuild`) and check the CT still
   answers on its IP. This also works unchanged on Incus.
2. **Move:** as §2 (`pct stop`, `vzdump`, extract, `incus-migrate`). Profiles `default lan`, and always
   `security.nesting=true`: NixOS needs it. The whole rootfs moves, including `/var/lib`,
   `/var/lib/nixos` (the uid map, so service users keep their IDs) and `/etc/nixos`. No per-service data
   copy is needed.
3. **Switch the platform module:** in `hardware-configuration.nix`, replace the `proxmox-lxc.nix` import
   and the `proxmoxLXC` block with:
   ```nix
   imports = [ (modulesPath + "/virtualisation/lxc-container.nix") ];
   ```
   Keep the networking from step 1. Rsync the flake, run `rebuild` in the container, then
   `incus restart <name>`, and check `systemctl --failed` and the service.
4. **Per-template extras:**
   - pihole: the password env file `/var/lib/secrets/pihole.env` moves with the rootfs.
   - thelounge: the `HOME`/symlink fix is in the config, so nothing extra.
   - Any guest using sops-nix: the age key lives in the rootfs and moves with it. Check `/run/secrets`
     after boot.
   - Update the README status line in each template (pve CT id → Incus instance).

Rollback is the same as §2: the pve CT is untouched apart from step 1, which is harmless on pve.

## 4. NixOS VM 813 (fluxer): disk → incus-migrate

`net0` uses `matchConfig.Name = "en*"` with a static .99, so it comes up under Incus without changes.
```sh
# pve
qm shutdown 813 && qm set 813 --onboot 0
incus-migrate
```
When `incus-migrate` asks:
- **type:** virtual machine
- **source:** `/dev/pve/vm-813-disk-0` (the 96G virtio0)
- **UEFI:** yes
- **Secure Boot:** no (NixOS isn't signed)
- **profiles:** `default lan`
- **config:** `limits.cpu=8 limits.memory=12GiB`

The whole 96 GiB is copied, about 15 minutes at 1 Gbit/s.

Then:
```sh
# Incus host
incus config device override fluxer root size=96GiB
incus start fluxer
incus console fluxer      # watch it boot; Ctrl-a q to leave
```
- **Check:** docker compose under user `apps`, the backups, and the bot websites through edge.
- **Cutover:** edge already points at .99, so nothing changes there.
- **Afterwards, in `fluxer/nixos`:** drop `services.qemuGuest`, add `virtualisation.incus.agent.enable =
  true;` (it makes `incus exec` work), and stop importing `proxmox-image.nix`. The disk layout and
  bootloader stay, so keep the existing `fileSystems`/`boot.loader`. Rebuild.
- **Rollback:** `incus stop fluxer`, then `qm start 813`.

## 5. Order

1. **Pilot:** CT 125 bookstack (§2). Time it, and check the uid shift and the IP.
2. **Debian CTs:** 120, 175, 121, 108. Then 133 mysql, in the same window as its clients.
3. **NixOS CTs:** 815 thelounge → 810 nitter → 814 pihole → 801 vaultwarden → 805 authentik → 804
   nextcloud. Do step 1 of §3 for all of them first: it can be done ahead of time and doesn't take
   them down.
4. **VM 813 fluxer** (§4): needs the most RAM and has the longest copy.
5. **Cleanup on pve:** only after a week of the Incus copy running fine. Per your rule, delete only
   guests in 800–899 that carry the `mcp-managed` tag; the 1xx guests are yours to delete by hand.

## 6. Backups on Incus (PBS stays on pve)
- **Snapshots:** `incus config set <name> snapshots.schedule "@daily" snapshots.expiry 7d`. They're btrfs
  snapshots on the pool, which protects against mistakes but not against losing the disk.
- **Off-host copy:** `incus export <name> /path/<name>.tar.zst --optimized-storage` to a disk that isn't
  the SN770M, e.g. NFS from pve's `/mnt/10tb`. Or run it from a systemd timer on the Incus host.
- **Templates with their own backup jobs** (fluxer `modules/backup.nix`) keep working unchanged.
