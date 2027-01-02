# forgejo

[git.gay's Forgejo fork](https://git.gay/gitgay/forgejo), `https://git.<lab-domain>`: a Git
server for one person. Proxmox LXC 826 on `<forgejo-ip>`.

| What | Where |
| --- | --- |
| App | `forgejo.service` on :3000 (open to the edge only) |
| Package | `pkgs/forgejo.nix`: the fork's source with nixpkgs' recipe (how to update: in the file) |
| Database | local PostgreSQL, `forgejo`; dumped to `/var/backup/postgresql` before each backup |
| Data | `/var/lib/forgejo` (repositories, LFS, packages, `custom/conf` keys) |

Sign-up is off, new repositories are private unless changed, and visitors see only public
ones. Git works over HTTPS (push with an access token: Settings > Applications) and, from the LAN only, over SSH (Forgejo's own server on port 2222; the desktop's SSH config maps the name to it, add your public key under Settings > SSH / GPG keys).

Aliases on the host: `fjl` (logs), `fjr` (restart), `fjh` (health check).

## Actions: checks, automerge, GitHub

`modules/runner.nix` runs a Forgejo Actions runner on this host (label `nixos`, jobs run
directly on the host, at most 2.5 GB; give the container 4 GiB). Its token is made and registered by itself. In
`.forgejo/workflows` of a repository:

| Workflow | What it does |
|---|---|
| `checks` | the checks, on pull requests and on `main`; then merges a pull request labelled `automerge` |
| `sync-github` | after each push to `main` and every 15 minutes: brings `main` level with GitHub, in both directions, after the leak check. It never overwrites; if both sides have their own commits it fails and says what to do |

Once per setup, or to replace the keys: `scripts/actions-setup.sh` (asks for a Forgejo
access token with "repository" and "issue", both Read and write). Another repository: add it to the list in that script and copy the workflows.

Forgejo refuses a merge through its API from a job, so `automerge` pushes the merge commit
itself and then marks the pull request as "Manually merged". The script switches on the
repository setting that needs. If a merged pull request still shows as open, run the script
(from an up-to-date checkout) and add the `automerge` label again.

## First account, or a new password

On the host:

```bash
forgejo-admin user create --admin --username <name> --email <address> --random-password
forgejo-admin user change-password --username <name> --password <new password>
```

The first prints the password once and asks for a new one at the first login.

## Limits of the fork

It has Codeberg's fixed caps on how fast one account can open issues and comment; they are
not a setting. nixpkgs' `forgejo` of the same version runs on the same data without them.

## Backups

Every hour `restic-backups-forgejo` uploads a fresh database dump and
`/var/lib/forgejo` to its own Backblaze bucket, encrypted (`modules/backup.nix`). Kept: 24
hourly, 5 daily, 3 weekly, 2 monthly. The standby server fetches its copy from there. A failure
shows up as a failed unit in monitoring. The B2 key and the restic password are in `secrets/backup.env`; set or replace the key with
`scripts/backup-secret.sh`.

On the host, as root (`sudo -i`):

```bash
systemctl start restic-backups-forgejo     # back up now
restic-forgejo snapshots
```

Restore everything (database and files must come from the same snapshot):

```bash
systemctl stop forgejo
restic-forgejo restore latest --target /var/restore
rsync -a --delete /var/restore/var/lib/forgejo/ /var/lib/forgejo/
sudo -u postgres dropdb forgejo
# The dump creates the database itself, so don't create it first.
zcat /var/restore/var/backup/postgresql/forgejo.sql.gz |
  sudo -u postgres psql -q -v ON_ERROR_STOP=1 postgres
systemctl start forgejo-secrets forgejo
rm -r /var/restore
```

## While Forgejo runs on the standby server
`modules/standby.nix` turns on `common/modules/app-lock.nix`. It keeps Forgejo, its Actions runner and the hourly backup off here,
through updates and restarts, so that two copies never take changes at once. `app-lock status` tells,
`sudo app-lock on` stops and locks, `sudo app-lock off` starts again and also ends the waiting below.

- After every boot the host asks public DNS for the app's name before the app starts. A Cloudflare address means
  "switched while we were down", so it locks itself. Without an answer it waits.
- **Never turn on Cloudflare's proxy for the app's name while it runs here**: the next restart would lock it.

## Install

`scripts/age-keys.sh forgejo`, secrets into `secrets/`, then
`DISK=64 START=1 scripts/install-lxc.sh forgejo 826`.
