# cache

LAN binary cache for the NixOS hosts: harmonia on port 5000, in an unprivileged
Proxmox LXC (CT 821, `<cache-ip>`). It holds every host's built system, so comin on
the hosts downloads instead of building, and pve does one build per commit (on the
admin machine) instead of twenty.

## How a commit reaches the hosts

1. You merge to `main`.
2. `scripts/cache-build.sh` on the admin machine (a systemd user timer; install steps
   at the top of the script) sees the new commit, builds every
   `nixosConfigurations.<name>`, copies the closures here with `nix copy`, and pins each
   as `/nix/var/nix/profiles/cache/<name>` (a profile, so rollbacks stay too).
3. Only when all of that worked does it move the `built` branch to the commit.
4. comin on every host follows `built`, sees the commit within a minute, evaluates it,
   and substitutes everything from here (signed with `nixos-cache-1`, trusted by
   `gitops.nix`).

A commit that does not build never reaches `built`, so no host deploys it. While the
admin machine is off nothing deploys; `scripts/deploy.sh <name>` still works by hand.
If the cache is down, hosts fall back to cache.nixos.org and build the rest themselves.

## Secrets

| File | What |
| --- | --- |
| `secrets/cache-signing-key` | harmonia's signing key (`nix key generate-secret`, name `nixos-cache-1`); the public half is `gitops.cachePublicKey` |
| `secrets/nix-access-tokens` | GitHub token for the private `site` input (comin's own builds) |

To rotate the key: generate a new one into `secrets/cache-signing-key` with sops,
update `gitops.cachePublicKey` in every `gitops.nix` in the same commit.

## Install

```bash
CORES=2 MEMORY=2048 DISK=256 START=1 scripts/install-lxc.sh cache 821
```

The server systems together are about 24 GiB deduplicated (the desktop is not built
into the cache); 256 GiB leaves plenty of room for 14 days of generations. Check from anywhere on the LAN:
`curl http://<cache-ip>:5000/nix-cache-info`.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
