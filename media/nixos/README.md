# media: Plex + Jellyfin (NixOS LXC, CT 809, <media-ip>)

Plex and Jellyfin in one unprivileged Proxmox container, transcoding on the host's AMD
iGPU (radeonsi VA-API). Replaced Plex on CT 123 (.241, now stopped, onboot=0) and
Jellyfin, Sonarr, Radarr, Lidarr, Prowlarr, Bazarr and Unpackerr on CT 129 (.38, now
stopped, onboot=0; its Fleet/orbit osquery agent was not moved).

| Service  | Port  | Data                                              | Proxy                         |
|----------|-------|---------------------------------------------------|-------------------------------|
| Plex     | 32400 | `/var/lib/plex/Plex Media Server`                 | `plex.<lab-domain>` (edge)    |
| Jellyfin | 8096  | `/var/lib/jellyfin` (+ `config/`), `/var/cache/jellyfin` | edge: jellyfin.<lab-domain> |
| Sonarr   | 8989  | `/var/lib/sonarr`                                 | none                          |
| Radarr   | 7878  | `/var/lib/radarr`                                 | none                          |
| Lidarr   | 8686  | `/var/lib/lidarr`                                 | none                          |
| Prowlarr | 9696  | `/var/lib/private/prowlarr` (DynamicUser)         | none                          |
| Bazarr   | 6767  | `/var/lib/bazarr`                                 | edge: bazarr.<lab-domain>      |
| Unpackerr| -     | config `/var/lib/secrets/unpackerr.conf` (root 0600) | -                          |
| Seerr    | 5055  | `/var/lib/seerr` (DynamicUser, `/var/lib/private/seerr`) | edge: seerr.<lab-domain> |

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11 + home-manager, host `media`.
- `hosts/media/`: base system (admin user, zsh, sshd) and the Proxmox LXC module. The
  comment in `hardware-configuration.nix` lists the required `pct config` entries:
  iGPU devices (`gid=303` render / `gid=26` video), five bind mounts from `/mnt/10tb`,
  and the `lxc.idmap` that maps gid 1000 (host `zoey`, owner of the media) 1:1.
- `modules/media.nix`: Plex (pinned to 1.43.6; nixpkgs has 1.43.5), Jellyfin with
  VA-API, `hardware.graphics`, and group `media-files` (gid 1000) for both services.
- `modules/seerr.nix`: Seerr, package from the `nixpkgs-unstable` flake input (only
  Seerr uses it; update with `nix flake update nixpkgs-unstable`). Installed fresh on
  2026-12-03; the old Seerr CT (.125) had been deleted.
- `modules/arr.nix`: Sonarr, Radarr, Lidarr, Prowlarr and Bazarr (26.11 modules), plus
  Unpackerr 1.0.1 (official static binary, since nixpkgs has 0.16.1) in its own unit.
  The apps that write media run in group `media-files` with UMask 0002. Downloads go to
  Deluge on the Proxmox host (<pve-ip>:8112), saving to `/mnt/10tb/torrents`.
  Sonarr is 5.0.0, which upstream still calls beta; it shows a health warning about the
  update branch. Updates come from nixpkgs, not from the app.
- `scripts/migrate-media.sh`: the one-time Plex/Jellyfin migration from CT 123/129.
- `scripts/migrate-arr.sh`: the one-time *arr/Bazarr/Unpackerr migration from CT 129.

## HDR / Dolby Vision tone mapping
Jellyfin tone-maps HDR with OpenCL. It comes from Mesa's rusticl (`mesa.opencl`,
`RUSTICL_ENABLE=radeonsi`), not AMD's ROCm. Jellyfin always requests the OpenCL
device by `device_vendor="Advanced Micro Devices"`, but rusticl reports the vendor as
"AMD". So `modules/media.nix` points Jellyfin's `--ffmpeg` at a wrapper that changes
only that string. Without the wrapper, HDR/DV transcodes fail with "No such device".
Tested: 4K Dolby Vision P7 to 4K HEVC SDR (20 Mbit/s) at about 1.25x realtime.

## Deploy
```sh
rsync -a --delete --rsync-path='sudo rsync' --chown=root:root ./ zastra@<media-ip>:/etc/nixos/
ssh zastra@<media-ip> sudo nixos-rebuild switch --flake /etc/nixos#media
```

## Checks
- `gpu`: VA-API profiles on renderD128. `gputop`: iGPU load while transcoding.
- `plexl` / `jfl`: follow logs. `plexr` / `jfr`: restart.
- Jellyfin's transcoding settings live in `config/encoding.xml` and are edited in the
  dashboard (`forceEncodingConfig` is off).

## Updating Plex
Set `plexVersion` and `sha256` in `modules/media.nix`; get the hash with
`nix-prefetch-url https://downloads.plex.tv/plex-media-server-new/<ver>/debian/plexmediaserver_<ver>_amd64.deb`.

## Rollback
Stop CT 809's services, then on CT 123 `systemctl enable --now plexmediaserver`
(start the CT and set onboot=1), on CT 129 `systemctl enable --now jellyfin`, point the
edge vhost back to .38, and restore Sonarr/Radarr's `*.db.bak-2026-12-03` (or edit
their Jellyfin connection).

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
