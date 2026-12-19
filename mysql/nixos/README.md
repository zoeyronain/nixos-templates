# mysql: Percona Server 9.7 for the Minecraft servers (NixOS LXC, CT 820, <mysql-ip>)

Replaced CT 133 (Debian 13, MySQL Community 9.7.4; now stopped, onboot=0). It took over
CT 133's address, so the plugins' JDBC URLs did not change.

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11 + home-manager, host `mysql`.
- `hosts/mysql/`: base system (admin user, zsh, sshd) and the Proxmox LXC module.
- `modules/mysql.nix`: `services.mysql` with `percona-server_9_7` (a drop-in MySQL 9.7;
  nixpkgs' `mysql` is only 8.4), TCP 3306 for the LAN, X protocol off, nightly dumps.

## Data and accounts
Moved as a logical dump (`mysqldump --databases` of every non-system database) plus each
account's `SHOW CREATE USER` (password hash as hex) and `SHOW GRANTS`, so every plugin
keeps its user and password. CT 133's `root` was not carried over: here
`root@localhost` uses auth_socket (`sudo mysql`). Accounts live in the database, not in
Nix: manage them with SQL.

Databases: auth, characters, hotfixes, world (TrinityCore, empty), discordSRV, fleet,
hardcore, hardcoresrv, hydiscordx, imageframe, luckperms, mcmmo, plan, pronouns,
pronounsMC, rpgleveling, skinsrestorer, tab. A new database must also go into
`databases` in `modules/mysql.nix` to be backed up.

## State
| Path | What |
| --- | --- |
| `/var/lib/mysql` | data directory (binlogs kept 7 days) |
| `/var/backup/mysql/<db>.gz` | last nightly dump (03:30) |

## Day to day
Changes deploy through comin (see `../../README.md`). Restoring one database:
`zcat /var/backup/mysql/<db>.gz | sudo mysql <db>`.

Aliases: `sql` (`sudo mysql`), `sqlc` (connected clients), `sqll` (logs), `sqlr` (restart).

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
