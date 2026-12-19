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

## Forgotten password

BookOrbit can only e-mail a reset link when mail is set up in the app. Without it, run
`bookorbit/nixos/scripts/reset-password-link.sh` in your own terminal and open the link.
Passwords need 8 characters with upper case, lower case and a digit.

## Library

- After adding or moving files in the NAS folder, press **Scan**. Books whose files are
  gone are marked missing; delete those entries in the app.
- Files that only existed inside the old container are in `from-bookorbit/`.

## Migration from the Debian CT 175

Done on 2026-12-10; kept for reference. From the repo root, with nixos-site's `bookorbit`
address merged:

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

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
