# vaultwarden — NixOS + Home Manager

```
flake.nix                        nixos-26.11 + home-manager release-26.11, host `vaultwarden`
hosts/vaultwarden/               base system, admin user, sshd; Proxmox LXC (CT 801, <vaultwarden-ip>)
modules/vaultwarden.nix          services.vaultwarden on 0.0.0.0:8000 (HTTP), sqlite, nightly backup
modules/ddclient-cloudflare.nix  same module as edge; no records (edge owns vault.<id-domain>)
home/default.nix                 Home Manager: zsh, starship, git, vw* aliases
scripts/migrate-vaultwarden.sh   streams /opt/vaultwarden/{data,.env} from CT 103 into CT 801
scripts/backup-secret.sh         asks for the Backblaze key of the off-site backup, writes secrets/backup.env
```

TLS terminates on edge: `edge/nixos/nginx/conf.d/vault.<id-domain>.conf` proxies to
`http://<vaultwarden-ip>:8000`.

## New container
Build `.#nixosConfigurations.vaultwarden.config.system.build.tarball`, upload it as a fresh
template, create the CT (unprivileged, nesting=1), then `pct push` this flake into `/etc/nixos`.

## Migration
`./scripts/migrate-vaultwarden.sh 103 801` stops the old service, then copies the data and `.env`
(minus ROCKET_TLS/ADDRESS/PORT, DATA_FOLDER, WEB_VAULT_*) to `/var/lib/vaultwarden` and
`/var/lib/secrets/vaultwarden.env`. The unit stays inactive until that env file exists.

## Backups
Every night at 23:00 `backup-vaultwarden` copies the vault to `/var/backup/vaultwarden` on the same
host. Every hour `restic-backups-vaultwarden` uploads a checked copy of the database, the key,
attachments and sends to Backblaze, encrypted (`modules/backup.nix`). Kept: 24 hourly, 5 daily,
3 weekly, 2 monthly. A failure shows up as a failed unit in monitoring. Set or replace the key with
`scripts/backup-secret.sh`. `config.json` is not in it, only in the nightly copy.

On the host, as root (`sudo -i`):

```bash
systemctl start restic-backups-vaultwarden     # back up now
restic-vaultwarden snapshots

# Restore. What was saved in the vault after that snapshot is lost.
restic-vaultwarden restore latest --target /var/restore
systemctl stop vaultwarden
rm -f /var/lib/vaultwarden/db.sqlite3-wal /var/lib/vaultwarden/db.sqlite3-shm
cp -a /var/restore/var/lib/vaultwarden/. /var/lib/vaultwarden/
cp -a /var/restore/var/lib/vaultwarden-offsite/db.sqlite3 /var/lib/vaultwarden/
chown -R vaultwarden:vaultwarden /var/lib/vaultwarden
systemctl start vaultwarden
rm -r /var/restore
```

## Secrets never enter the Nix store
`vaultwarden.env` (ADMIN_TOKEN etc.), `rsa_key.pem` and the database are copied by the script only.

## authentik Agent

SSH login with an authentik account (`common/modules/authentik-agent.nix`; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
