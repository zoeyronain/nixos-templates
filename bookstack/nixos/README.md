# bookstack: BookStack for wiki.<lab-domain> (NixOS LXC, CT 817, <bookstack-ip>)

Replaced CT 125 (Debian 13, Apache + PHP 8.3 + MariaDB, BookStack v26.09.2; now
stopped, onboot=0). It took over CT 125's address, so the edge's `wiki.<lab-domain>`
vhost (proxy to `<bookstack-ip>:80`) did not change.

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11 + home-manager, host `bookstack`.
- `hosts/bookstack/`: base system (admin user, zsh, sshd) and the Proxmox LXC module.
- `modules/bookstack.nix`: the upstream `services.bookstack` module (PHP-FPM + nginx on
  :80, no TLS), BookStack pinned to v26.09.3 (nixpkgs has 25.12.3, older than the
  database), local MariaDB with socket auth, nightly `mysqldump` to `/var/backup/mysql`.
- `secrets/bookstack-app-key`: CT 125's `APP_KEY`. It encrypts some database fields
  (MFA secrets), so keep it with the database.

## State
| Path | What |
| --- | --- |
| `/var/lib/mysql` | database `bookstack` |
| `/var/lib/bookstack/public/uploads` | images |
| `/var/lib/bookstack/storage/uploads` | attachments |
| `/var/backup/mysql/bookstack.gz` | last nightly dump (03:15) |

An "An Error Occurred" page with `No application encryption key` in laravel.log means
the cached config predates the key: `sudo systemctl restart bookstack-setup phpfpm-bookstack`.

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
`secrets/bookstack-api-token`; how to create it is at the top of the script. The
homelab docs are synced into BookStack through it, from the private docs repo.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
