# immich: Immich for pics.<lab-domain> (NixOS LXC, CT 811, <immich-ip>)

Replaced VM 113 (Ubuntu 26.04, Docker Compose in `/home/zastra`; now stopped, onboot=0).
The edge (CT 802) proxies `pics.<lab-domain>` to `<immich-ip>:2283`; that vhost did not
change. VM 113's Fleet/orbit osquery agent was not moved.

| What      | Where                                                            |
|-----------|------------------------------------------------------------------|
| Server    | `immich-server` :2283 (Immich 3.4.2 from nixos-26.11)            |
| ML        | `immich-machine-learning` :3003 (localhost, CPU), models in `/var/cache/immich` |
| Library   | `/data` = host `/mnt/10tb/immich` (mp0), owner 102283 (immich 2283), 0700 |
| Database  | PostgreSQL 18 + VectorChord, unix socket, peer auth (no password) |
| Redis     | `redis-immich`, unix socket                                      |
| DB dumps  | `/data/backups` (Immich's nightly job, as before)                |

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11 + home-manager, host `immich` (same pin as the
  other hosts).
- `hosts/immich/`: base system (admin user, zsh, sshd) and the Proxmox LXC module; the
  comment in `hardware-configuration.nix` has the required `pct config` mount.
- `modules/immich.nix`: the upstream `services.immich` module. `mediaLocation = "/data"`
  is the path the Docker container used, so the file paths stored in the DB carry over
  unchanged. `settings` is null: server settings stay in the DB / admin UI.
- `scripts/migrate-immich.sh`: the one-time migration (`dump`, `copy`, `restore`, `cutover`).

## Migration notes
- The database was restored from a fresh `pg_dump -Fc` (Postgres 14, VectorChord 0.4.3)
  into Postgres 18 with VectorChord 1.1.1, `--no-owner --role=immich`, extension entries
  skipped (the module creates them). The vector indexes are rebuilt during the restore.
- VM 113's DB password lived in its `compose.yaml`; the new DB has no password (unix
  socket + peer auth), so nothing secret is in this repo or the Nix store.

## Deploy
```sh
rsync -a --delete --rsync-path='sudo rsync' --chown=root:root ./ zastra@<immich-ip>:/etc/nixos/
ssh zastra@<immich-ip> sudo nixos-rebuild switch --flake /etc/nixos#immich
```
New container: build `.#nixosConfigurations.immich.config.system.build.tarball` and upload
it as a template. Give it a 32 GB root disk: an update adds almost 4 GB, which 16 GB could not
hold (grown 2027-01-02). Aliases: `iml` / `imml` (logs), `imr` (restart), `imh` (ping),
`imv` (version), `impsql`, `rebuild`.

## Updating Immich
Immich follows nixpkgs (`nix flake update nixpkgs`). Read the release notes for breaking
changes first; the module reindexes VectorChord on extension updates.

## Rollback
`pct shutdown 811`, then `qm set 113 --onboot 1 && qm start 113`. First, in the VM, run
`sudo chown -R 100998:100998 /home/zastra/postgres && sudo chgrp 1000 /home/zastra/postgres`:
the migration's root-mode database container chowned it to 999, and the VM's stack runs
under rootless Docker as zastra (container uid 999 = 100998), so its Postgres can't read it
otherwise. Also run `REINDEX DATABASE immich;` once it's up: during the migration a second
Postgres ran on that data directory for about a minute. The VM's disk was only
read during the migration; it still has .122 and its own copy of the library and DB
(anything added on CT 811 after the cutover is not in it).

## authentik Agent

SSH login with an authentik account (`common/modules/authentik-agent.nix`; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
