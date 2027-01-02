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
use it in `databases` in `modules/postgres.nix`. TLS and a password are required. A new
account has no password and cannot log in until one is set:
`sudo -u postgres psql -c '\password <name>'`.

The databases start empty. Nothing uses this server until an app is moved to it.

## State
| Path | What |
| --- | --- |
| `/var/lib/postgresql/18` | data directory |
| `/var/lib/postgresql/tls` | self-signed certificate, made on the first start |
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
