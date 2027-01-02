# bookstack: BookStack for wiki.<lab-domain> (NixOS LXC, CT 817, <bookstack-ip>)

Replaced CT 125 (Debian 13, Apache + PHP 8.3 + MariaDB, BookStack v26.09.2; now
stopped, onboot=0). It took over CT 125's address, so the edge's `wiki.<lab-domain>`
vhost (proxy to `<bookstack-ip>:80`) did not change.

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11 + home-manager, host `bookstack`.
- `hosts/bookstack/`: base system (admin user, zsh, sshd) and the Proxmox LXC module.
- `modules/bookstack.nix`: the upstream `services.bookstack` module (PHP-FPM + nginx on
  :80, no TLS), BookStack pinned to v26.09.3 (nixpkgs has 25.12.3, older than the
  database), local MariaDB with socket auth.
- `modules/backup.nix`: hourly backup to Backblaze, see "Backup".
- `secrets/bookstack-app-key`: CT 125's `APP_KEY`. It encrypts some database fields
  (MFA secrets), so keep it with the database.

## State
| Path | What |
| --- | --- |
| `/var/lib/mysql` | database `bookstack` |
| `/var/lib/bookstack/public/uploads` | images |
| `/var/lib/bookstack/storage/uploads` | attachments |
| `/var/backup/mysql/bookstack.gz` | last dump, made before every backup |

An "An Error Occurred" page with `No application encryption key` in laravel.log means
the cached config predates the key: `sudo systemctl restart bookstack-setup phpfpm-bookstack`.

## Backup
Every hour `restic-backups-bookstack` uploads a fresh database dump, the images and the attachments to
Backblaze, encrypted (`modules/backup.nix`). Kept: 24 hourly, 5 daily, 3 weekly, 2 monthly. The standby
server fetches its copy from there. The B2 key and the restic password are in `secrets/backup.env`; set or
replace the key with `../../scripts/backup-secret.sh bookstack`. `APP_KEY` is not in the backup, it is
in this repo.

On the host, as root (`sudo -i`):

```bash
systemctl start restic-backups-bookstack     # back up now
restic-bookstack snapshots
# Restore everything:
restic-bookstack restore latest --target /var/restore
systemctl stop phpfpm-bookstack
zcat /var/restore/var/backup/mysql/bookstack.gz | mariadb bookstack
cp -a /var/restore/var/lib/bookstack/. /var/lib/bookstack/
systemctl restart bookstack-setup phpfpm-bookstack
rm -r /var/restore
```

## While the wiki runs on the standby server
`modules/standby.nix` turns on `common/modules/app-lock.nix`. It keeps PHP-FPM, docs-sync and the hourly backup off
here, through updates and restarts, so that two wikis never take changes at once.

```bash
app-lock status          # unlocked | locked
sudo app-lock on         # stop and keep off (talos-nixidy's scripts/switch.sh runs this)
sudo app-lock off        # start again; also ends the waiting below
```

- After every boot the host asks public DNS for the wiki's name before the wiki starts. A Cloudflare address means
  "switched while we were down", so it locks itself. Without an answer it waits.
- **Never turn on Cloudflare's proxy for the wiki's name while it runs here**: the next restart would lock it.

## Day to day
Changes deploy through comin (see `../../README.md`). `bookstack-setup` runs
`artisan migrate` before PHP-FPM starts, so an upgrade only means bumping `version`
and both hashes in `modules/bookstack.nix` (set them to `lib.fakeHash`, build, copy
what nix reports).

Aliases: `bsl` (service logs), `bsr` (restart PHP-FPM), `bsh` (HTTP status of /login).
Application errors: `/var/lib/bookstack/storage/logs/laravel.log`.
`sudo systemctl restart bookstack-setup` reruns the maintenance steps (clear caches,
migrate, rebuild caches) without a deploy.

## API
`../../scripts/bookstack-api.sh` calls the API on this host with the token in
`secrets/bookstack-api-token`; how to create it is at the top of the script.

The homelab docs sync themselves: `modules/docs-sync.nix` checks the private docs
repo's main branch every 10 minutes (read-only deploy key in
`secrets/gitbooks-deploy-key`) and, when `documentation/` changed, runs the repo's
`scripts/bookstack_sync.py` here with the same token. `journalctl -u docs-sync` shows
what it wrote; `systemctl start docs-sync` runs it now.

## authentik Agent

SSH login with an authentik account (`common/modules/authentik-agent.nix`; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
