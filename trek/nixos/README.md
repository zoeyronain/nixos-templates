# trek: TREK travel planner for trek.<lab-domain> (NixOS LXC, CT 818, <trek-ip>)

Replaces CT 120 (Debian 13, community-scripts install of TREK built from
source in `/opt/trek`, running as root). It takes over CT 120's address, so the
edge's `trek.<lab-domain>` vhost (proxy to `<trek-ip>:3000`) does not change.

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11 + home-manager, host `trek`.
- `hosts/trek/`: base system (admin user, zsh, sshd) and the Proxmox LXC module.
- `pkgs/trek.nix`: TREK built from its GitHub release with `buildNpmPackage` (there
  is no nixpkgs package), the way upstream's Dockerfile does it. better-sqlite3 is
  compiled from source; its bundled prebuilt binaries are removed.
- `modules/trek.nix`: `trek.service` as user `trek` on :3000 (no TLS), the
  settings CT 120 used. It also points TREK at KDE's KItinerary extractor
  (`KITINERARY_EXTRACTOR_PATH`), which reads bookings from tickets and confirmation
  mails. TREK logs `extractor found` at start when it works. The extractor is a Qt program,
  so the service sets `QT_QPA_PLATFORM=offscreen` and a cache folder in `/tmp`.

## State
Everything is in `/var/lib/trek`; the package links `server/data` and
`server/uploads` there.

| Path | What |
| --- | --- |
| `data/travel.db` (+ `-wal`, `-shm`) | SQLite database |
| `data/.encryption_key`, `data/.jwt_secret` | made by TREK on first start; keep them with the database |
| `data/logs/trek.log` | application log |
| `uploads/` | files, covers, avatars, photos, journey, places |

There is no app secret in `secrets/`: the keys live with the data, as above.
TREK's own backups (Admin → Backups) go to `data/` too.

## Day to day
**Memory: give the CT 6 GB** (`MEMORY=6144 scripts/install-lxc.sh trek <vmid>`,
or `pct set <vmid> --memory 6144`; no swap: pve's pin-ccd1.sh hook sets `swap: 0`). comin builds on the host, and a TREK
update compiles the client and server (upstream gives Node a 4 GB heap). At 2 GB the
5.2.2 update starved the CT until TREK stopped answering. TREK itself uses ~400 MB.

**Disk: 32 GB** (`DISK=32` for `install-lxc.sh`; grown from 16 GB on 2027-01-01).

Changes deploy through comin (see `../../README.md`). To update TREK: bump
`version` in `pkgs/trek.nix`, set `hash` and `npmDepsHash` to `lib.fakeHash`, build,
and copy the hashes nix reports. TREK migrates its database on start.

Aliases: `trl` (service logs), `trr` (restart), `trh` (HTTP status of /api/health).
`trek-cli reset-admin.js` runs a server script as the service user.

## authentik Agent

SSH login with an authentik account (`common/modules/authentik-agent.nix`; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
