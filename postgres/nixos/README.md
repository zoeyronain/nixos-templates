# postgres: shared PostgreSQL 18 (NixOS LXC, CT 827, <postgres-ip>)

One server for several apps, so that one live copy on the standby server covers them all.
The standby runs PostgreSQL 18 too; a live copy only works between equal major versions,
so bump both together.

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11 + home-manager, host `postgres`.
- `hosts/postgres/`: base system and the Proxmox LXC module.
- `modules/postgres.nix`: the server, its databases, nightly dumps, firewall.

## Databases
Each app has a database and an account of the same name, listed with the one host that may
use it in `databases` in `modules/postgres.nix`. A password is required, and TLS too except
for PluralKit, whose Rust parts are built without it. `scripts/app-passwords.sh` makes the
passwords for this server and for the apps' host; an account without one cannot log in.

Fluxer checks the certificate: it needs the text of `ca.crt` in `FLUXER_POSTGRES_SSL_CA`.
Its database has the add-on `pg_stat_statements`, which only an administrator can create, so
load a dump with `pg_restore --no-owner --no-comments --role=fluxer`.

The databases start empty. Fluxer and PluralKit use this server since 2027-01-02: while it is
down, both are down. How they were moved, and the way back: `../../fluxer/nixos/README.md`.
PluralKit's .NET part can use TLS (`SSL Mode=Require;Trust Server Certificate=true`).

New passwords: delete the three files `scripts/app-passwords.sh` names, run it again, deploy
both hosts and restart the apps. Until both are deployed, new connections are refused.

## Live copy
`modules/standby.nix` opens an encrypted link to the standby server, where a read-only copy
of the whole server runs (`postgres-home` in `talos-nixidy`). Keys: `scripts/standby-link.sh`.
The last 8 GB of changes are kept for it while the link is down. Everything loaded here is
sent there too; after a big load it is minutes behind (about 3 MB/s).

## State
| Path | What |
| --- | --- |
| `/var/lib/postgresql/18` | data directory |
| `/var/lib/postgresql/tls` | certificate and its authority (`ca.crt`), made on the first start |
| `/var/backup/postgresql/<db>.sql.gz` | last nightly dump (03:10), on this machine only |

Restoring one database: a dump creates its database itself, so drop the broken one first,
then load it into `postgres`:
`zcat /var/backup/postgresql/<db>.sql.gz | sudo -u postgres psql -v ON_ERROR_STOP=1 postgres`.

## First installation
1. `postgres/nixos/scripts/secrets.sh` makes the host's key and its two secrets.
2. Commit `.sops.yaml` and `secrets/`, then
   `START=1 DISK=32 scripts/install-lxc.sh postgres 827` (vault unlocked, `NIXOS_BW_SESSION` set).

## Day to day
Changes deploy through comin (see `../../README.md`).
Aliases: `sql`, `sqlc` (connected clients), `sqll` (logs), `sqlr` (restart).
