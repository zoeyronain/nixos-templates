# elasticsearch: Elasticsearch 9.5 for Nextcloud full-text search (NixOS LXC, CT 819, <elasticsearch-ip>)

Replaced CT 108 (Debian 13, community-scripts Elasticsearch 9.5.5; now stopped,
onboot=0). It took over CT 108's address, so the nextcloud host's `elastic_host` did
not change. The index `nextcloud` came over as a snapshot.

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11 + home-manager, host `elasticsearch`.
- `hosts/elasticsearch/`: base system (admin user, zsh, sshd) and the Proxmox LXC module.
- `pkgs/elasticsearch.nix`: Elastic's release tarball (nixpkgs only has 7.17), run on
  nixpkgs' JDK 25. The bundled JDK and the ML native binaries are dropped.
- `modules/elasticsearch.nix`: `elasticsearch.service`, single node, HTTP :9200 without
  TLS, security on with the file realm. Only the nextcloud host may reach :9200.
- `secrets/elasticsearch-users`: the file realm's `users` file (`name:bcrypt-hash`):
  `nextcloud` (role `nextcloud_fts`: all on `nextcloud*`, ingest pipelines) and
  `admin` (superuser). Roles are in the module.
- `secrets/elasticsearch-admin`: the admin password (`/var/lib/secrets/elasticsearch-admin`).

The nextcloud user's password is CT 108's (`/var/lib/secrets/elasticsearch-nextcloud`
on the nextcloud host). To change a password, hash it with
`elasticsearch-users`, or `htpasswd -nbBC 10 '' <pw> | tr -d ':\n' | sed 's/^\$2y/$2a/'`, and
`sops edit secrets/elasticsearch-users`.

## State
| Path | What |
| --- | --- |
| `/var/lib/elasticsearch/data` | index `nextcloud`, cluster state |
| `/var/lib/elasticsearch/config` | rendered on every start; only `elasticsearch.keystore` is ES's own |
| `/var/lib/elasticsearch/snapshots` | `path.repo`: `es -XPUT _snapshot/local -H 'content-type: application/json' -d '{"type":"fs","settings":{"location":"/var/lib/elasticsearch/snapshots"}}'` |
| `/var/log/elasticsearch` | logs |

Losing the index is not fatal: `nextcloud-occ fulltextsearch:index` on the nextcloud
host rebuilds it from the files.

## Day to day
Changes deploy through comin (see `../../README.md`). To update Elasticsearch, bump
`version` and `hash` in `pkgs/elasticsearch.nix`; minor versions upgrade the index in
place.

Aliases: `es <path> [curl args]` (API as admin, e.g. `es '_cat/indices?v'`),
`esh` (cluster health), `esl` (logs), `esr` (restart).
From the nextcloud host: `sudo nextcloud-occ fulltextsearch:test` checks the whole chain.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
