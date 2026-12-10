# bookorbit

[BookOrbit](https://github.com/bookorbit/bookorbit) book library, `https://read.<lab-domain>`.
Proxmox LXC 824 on `<bookorbit-ip>`, using the nixpkgs package and module.

| What | Where |
| --- | --- |
| App | `bookorbit.service` on :3000 (LAN only, published by the edge) |
| Database | local PostgreSQL, `bookorbit` |
| App data | `/var/lib/bookorbit` |
| Library | `/books` = host `/mnt/10tb/books` (mp0), gid 1000 mapped 1:1 |
| Secrets | `secrets/bookorbit.env` (`JWT_SECRET`, `SETUP_BOOTSTRAP_TOKEN`) |

Aliases on the host: `bol` (logs), `bor` (restart), `boh` (HTTP check).

## Migration from the Debian CT 175

From the repo root, with nixos-site's `bookorbit` address merged:

1. `scripts/age-keys.sh bookorbit` (needs the vault unlocked).
2. `bookorbit/nixos/scripts/migrate-bookorbit.sh secrets`, then commit `.sops.yaml` and
   `secrets/`, and merge.
3. Create the CT on the temporary address:
   `. ~/projects/nixos-site/site-vars.sh; IP=$IP_MIGRATE_TMP scripts/install-lxc.sh bookorbit 824`
4. `bookorbit/nixos/scripts/migrate-bookorbit.sh mounts`
5. `bookorbit/nixos/scripts/migrate-bookorbit.sh copy`. BookOrbit on CT 175 is stopped
   from here on. Files that exist only in CT 175 are copied to `/mnt/10tb/books/from-bookorbit`.
6. `bookorbit/nixos/scripts/migrate-bookorbit.sh cutover`
7. Log in at `https://read.<lab-domain>`, scan the library, and check for books marked missing.
8. `scripts/ssh-config.sh`

To go back: `pct stop 824; pct start 175` on pve. Delete CT 175 once the new one has
proved itself.

Not carried over: the Python virtualenv CT 175 had for Kobo sync's Cloudflare workaround
(`KOBO_CLOUDSCRAPER_PYTHON`).
