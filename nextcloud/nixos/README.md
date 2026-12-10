# nextcloud — NixOS + Home Manager (Nextcloud 35 + Collabora Online)

Replaces the Ubuntu VM 119 `nextcloud.<lab-domain>` (<nextcloud-old-ip>). Runs as CT 804 at **<nextcloud-ip>**.

```
flake.nix                        nixos-26.11 + home-manager release-26.11, host `nextcloud`
hosts/nextcloud/                 base system, admin user, sshd; Proxmox LXC (CT 804)
modules/nextcloud.nix            Nextcloud 35 (PHP 8.5), MariaDB 11.8, Redis/valkey, APCu, nginx :80
modules/collabora.nix            Collabora Online :9980 (HTTP) for office.<lab-domain>
home/default.nix                 Home Manager: zsh, starship, git, occ/nc*/cool* aliases
scripts/migrate-nextcloud.sh     single-pass copy from the old VM (data, config.php, DB dump)
```

TLS terminates on edge (CT 802):
- `nextcloud.<lab-domain>.conf` points at `<nextcloud-ip>:80`.
- `office.<lab-domain>.conf` points at `<nextcloud-ip>:9980`.

## State
- `/var/lib/nextcloud/config/config.php`: the old instance config, including its secrets. NixOS
  layers `override.config.php` on top of it.
- `/var/lib/nextcloud/data`: user files, appdata and `nextcloud.log`.
- MariaDB database `nextcloud`, reached over the unix socket as user `nextcloud`.

## Full-text search
Nextcloud indexes into Elasticsearch 9.5 on **CT 819** (<elasticsearch-ip>:9200, template `../../elasticsearch`), using the
`fulltextsearch`, `fulltextsearch_elasticsearch` and `files_fulltextsearch` apps.
- **Login:** the Elasticsearch user is `nextcloud` with role `nextcloud_fts`, which allows only `nextcloud*` indexes
  and managing ingest pipelines. Both are defined in the elasticsearch template (`modules/elasticsearch.nix`, `secrets/elasticsearch-users`).
- **Password:** kept in `/var/lib/secrets/elasticsearch-nextcloud` on this host. occ writes it into
  the app config, as part of `elastic_host`.
- **Text extraction:** Elasticsearch's built-in `ingest-attachment` plugin does it. The standalone Tika
  server (CT 153) isn't used and is shut down.
- **Indexing:** `occ fulltextsearch:index` runs the initial index; after that, the cron job keeps it current.
  `occ fulltextsearch:test` checks the whole chain.

## Not carried over
- ClamAV and `files_antivirus`, dropped on purpose.
- The `ak-sysd` (authentik) and Fleet `orbit` host agents.
- The app store: apps come from `nextcloud35Packages.apps`. To add one, edit `extraApps`.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
