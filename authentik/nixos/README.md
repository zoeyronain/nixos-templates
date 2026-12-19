# authentik — NixOS + Home Manager (authentik 2026.11 under podman)

Replaces the Debian community-script CT 142 (authentik with Docker Compose in `/root`, plus an unused
Authelia). Runs as CT 805 at **<authentik-ip>**, the same IP CT 142 had, so its clients didn't change.

```
flake.nix                        nixos-26.11 + home-manager release-26.11, host `authentik`
hosts/authentik/                 base system, admin user, sshd; Proxmox LXC (CT 805, nesting + keyctl)
modules/authentik.nix            official server/worker/LDAP-outpost images (podman), PostgreSQL 16
home/default.nix                 Home Manager: zsh, starship, git, ak* aliases
scripts/migrate-authentik.sh     prepare (pull images) / cutover (stop old, move DB + secrets, start)
```

## Why images, not a Nix package
The database is on 2026.11.0; nixpkgs has 2026.5.6 and authentik-nix 2026.8.7, and authentik can't
downgrade. The images are pinned by tag + digest in `modules/authentik.nix`. Once a Nix build reaches the
running version, the authentik-nix module can replace the containers on the same database.

## Clients
- **Edge (CT 802):** `auth.<id-domain>.conf` proxies to `<authentik-ip>:9443`.
- **Nextcloud (CT 804):** its LDAP backend uses `ldap://<authentik-ip>:389` (the LDAP outpost).
- **Proxmox:** the `auth2` OpenID realm, via `https://auth.<id-domain>/application/o/proxmox/`.
- **Prometheus (CT 803):** scrapes `<authentik-ip>:9300`.
- Every other app uses the public URL.

## Ports
- **Server:** 9000 (HTTP), 9443 (HTTPS), 9300 (metrics).
- **Worker:** 9001, 9444 and 9301, on localhost only.
- **LDAP outpost:** 389, 636, and 9302 for metrics (localhost only).

All containers use host networking.

## State and secrets
- **PostgreSQL 16, database `authentik`:** nightly `pg_dump` to `/var/backup/postgresql` (03:15).
  The dump from CT 142 is kept as `/var/backup/authentik-ct142-2026-12-03.dump`.
- **`/var/lib/authentik/{data,certs,custom-templates}`:** mounted into the containers.
- **`/var/lib/secrets/authentik.env`:** holds the secret key, the DB password and the SMTP login.
- **`/var/lib/secrets/authentik-ldap.env`:** holds the LDAP outpost token.

The containers don't start until the secret files exist.

## Outposts
Both outposts are set to manual deployment (no integration). NixOS runs the LDAP outpost, and the
embedded outpost runs inside the server. The "Local Docker connection" was deleted, because there is
no Docker socket here.

## Upgrading
1. Bump `version` and both digests in `modules/authentik.nix`.
2. Run `rebuild`.

authentik migrates the database on start. Check the release notes for required intermediate versions.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
