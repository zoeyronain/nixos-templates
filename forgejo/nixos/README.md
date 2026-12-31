# forgejo

[git.gay's Forgejo fork](https://git.gay/gitgay/forgejo), `https://git.<lab-domain>`: a Git
server for one person. Proxmox LXC 826 on `<forgejo-ip>`.

| What | Where |
| --- | --- |
| App | `forgejo.service` on :3000 (open to the edge only) |
| Package | `pkgs/forgejo.nix`: the fork's source with nixpkgs' recipe (how to update: in the file) |
| Database | local PostgreSQL, `forgejo`; nightly dump in `/var/backup/postgresql` |
| Data | `/var/lib/forgejo` (repositories, LFS, packages, `custom/conf` keys) |

Sign-up is off, new repositories are private unless changed, and visitors see only public
ones. Git works over HTTPS only (push with an access token: Settings > Applications).

Aliases on the host: `fjl` (logs), `fjr` (restart), `fjh` (health check).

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

The nightly dump covers the database only and stays in the container. Repositories and
everything else in `/var/lib/forgejo` have no backup from this template.

## Install

`scripts/age-keys.sh forgejo`, secrets into `secrets/`, then
`DISK=64 START=1 scripts/install-lxc.sh forgejo 826`.
