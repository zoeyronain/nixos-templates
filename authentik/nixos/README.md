# authentik — NixOS + Home Manager (authentik 2026.11 under podman)

Replaces the Debian community-script CT 142 (authentik with Docker Compose in `/root`, plus an unused
Authelia). Runs as CT 805 at **<authentik-ip>**, the same IP CT 142 had, so its clients didn't change.

```
flake.nix                        nixos-26.11 + home-manager release-26.11, host `authentik`
hosts/authentik/                 base system, admin user, sshd; Proxmox LXC (CT 805, nesting + keyctl)
modules/authentik.nix            official server/worker/LDAP-outpost images (podman), PostgreSQL 16
modules/backup.nix               hourly backup to Backblaze, see "Backup"
home/default.nix                 Home Manager: zsh, starship, git, ak* aliases
scripts/migrate-authentik.sh     prepare (pull images) / cutover (stop old, move DB + secrets, start)
```

## Why images, not a Nix package
The database is on 2026.11.0; nixpkgs has 2026.5.6 and authentik-nix 2026.8.7, and authentik can't
downgrade. The images are pinned by tag + digest in `modules/authentik.nix`. Once a Nix build reaches the
running version, the authentik-nix module can replace the containers on the same database.

## Clients
- **Edge (CT 802):** `auth.<id-domain>.conf` proxies to `<authentik-ip>:9443`.
- **Nextcloud (CT 804):** its LDAP backend uses `ldap://<authentik-ip>:389` (the LDAP outpost).
- **Proxmox:** the `auth2` OpenID realm, via `https://auth.<id-domain>/application/o/proxmox/`.
- **Prometheus (CT 803):** scrapes `<authentik-ip>:9300`.
- Every other app uses the public URL.

## Ports
- **Server:** 9443 (HTTPS), 9300 (metrics, monitoring only), and 9000 (HTTP, not opened: only the
  LDAP outpost on this host uses it).
- **Worker:** 9001, 9444 and 9301, on localhost only.
- **LDAP outpost:** 389, 636, and 9302 for metrics (localhost only).

All containers use host networking.

## State and secrets
- **PostgreSQL 16, database `authentik`:** hourly `pg_dump` to `/var/backup/postgresql`, before every backup.
  The dump from CT 142 is kept as `/var/backup/authentik-ct142-2026-12-03.dump`.
- **`/var/lib/authentik/{data,certs,custom-templates}`:** mounted into the containers.
- **`/var/lib/secrets/authentik.env`:** holds the secret key, the DB password and the SMTP login.
- **`/var/lib/secrets/authentik-ldap.env`:** holds the LDAP outpost token.

The containers don't start until the secret files exist.

## Backup
Every hour `restic-backups-authentik` uploads a fresh database dump and the (so far empty) upload folders to
Backblaze, encrypted (`modules/backup.nix`). Kept: 24 hourly, 5 daily, 3 weekly, 2 monthly. The standby server
fetches its copy from there. The B2 key and the restic password are in `secrets/backup.env`; set or replace
the key with `../../scripts/backup-secret.sh authentik`. The secret key and the outpost's token are not in the
backup, they are in this repo.

On the host, as root (`sudo -i`):

```bash
systemctl start restic-backups-authentik     # back up now
restic-authentik snapshots
# Restore the database:
restic-authentik restore latest --target /var/restore
systemctl stop podman-authentik-ldap podman-authentik-worker podman-authentik-server
cd /tmp; sudo -u postgres dropdb authentik    # the dump makes it again
zcat /var/restore/var/backup/postgresql/authentik.sql.gz | sudo -u postgres psql -v ON_ERROR_STOP=1 -d postgres
systemctl start podman-authentik-server podman-authentik-worker podman-authentik-ldap
rm -r /var/restore
```

## While authentik runs on the standby server
`modules/standby.nix` turns on `common/modules/app-lock.nix`. It keeps the server, the worker, the LDAP outpost and the hourly backup off here,
through updates and restarts, so that two copies never take changes at once. `app-lock status` tells,
`sudo app-lock on` stops and locks, `sudo app-lock off` starts again and also ends the waiting below.

- After every boot the host asks public DNS for the app's name before the app starts. A Cloudflare address means
  "switched while we were down", so it locks itself. Without an answer it waits.
- **Never turn on Cloudflare's proxy for the app's name while it runs here**: the next restart would lock it.
- No internet after a boot means no authentik, so no logins through it: use the `-emrg` SSH names and `sudo app-lock off`.

## Outposts
Both outposts are set to manual deployment (no integration). NixOS runs the LDAP outpost, and the
embedded outpost runs inside the server. The "Local Docker connection" was deleted, because there is
no Docker socket here.

## Upgrading
1. Bump `version` and both digests in `modules/authentik.nix`.
2. Run `rebuild`.

authentik migrates the database on start. Check the release notes for required intermediate versions.
