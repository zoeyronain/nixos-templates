# nitter: Nitter for x.<lab-domain> (NixOS LXC, CT 810, <nitter-ip>)

Replaced CT 109 (Ubuntu, source build in `/home/nitter/nitter`; now stopped, onboot=0).
The edge (CT 802) proxies `x.<lab-domain>` to `<nitter-ip>:8080`; that vhost did not change.

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11 + home-manager, host `nitter`.
- `hosts/nitter/`: base system (admin user, zsh, sshd) and the Proxmox LXC module.
- `pkgs/pcre.nix`: PCRE 8.45 (v1). nixpkgs removed it, and Nim's `re` needs it, which
  is why nixpkgs marks `nitter` broken. Built without JIT, because the unit sets
  `MemoryDenyWriteExecute`.
- `pkgs/nitter.nix`: nixpkgs' `nitter` overridden to commit 376f149 (2026.09.07, the
  version CT 109 ran), built with `-d:usePcre` against `pkgs/pcre.nix`. It reuses
  nixpkgs' Nim lock file (the `requires` haven't changed).
- `modules/nitter.nix`: the upstream `services.nitter` module with the old
  `nitter.conf` settings, a local Redis cache, and port 8080 open.
- `scripts/migrate-nitter.sh`: the one-time migration (`prepare`, then `cutover`).

## Secrets (root-only, never in the Nix store)
- `/var/lib/secrets/nitter-sessions.jsonl`: X account session(s). Nitter doesn't
  start without it (`ConditionPathExists`). To replace it, write the new file (0600)
  and run `nitr`.
- `/var/lib/private/nitter/hmac`: the key that signs media URLs, carried over from
  CT 109.

## Deploy
Build on the workstation: compiling Nitter (Nim + gcc) needs more than the CT's
1 GB, and a `nixos-rebuild` that has to build it there fills RAM and swap and stalls the CT.
```sh
rsync -a --delete --rsync-path='sudo rsync' --chown=root:root ./ zastra@<nitter-ip>:/etc/nixos/
TOP=$(nix build --no-link --print-out-paths .#nixosConfigurations.nitter.config.system.build.toplevel)
# legacy ssh store + sudo: imports as root, so the unsigned local build is accepted
nix copy --to 'ssh://zastra@<nitter-ip>?remote-program=sudo%20nix-store' "$TOP"
ssh zastra@<nitter-ip> "sudo nix-env -p /nix/var/nix/profiles/system --set $TOP && sudo $TOP/bin/switch-to-configuration switch"
```
Changes that don't touch `pkgs/` can still use
`ssh zastra@<nitter-ip> sudo nixos-rebuild switch --flake /etc/nixos#nitter`.
Aliases: `nitl` (logs), `nitr` (restart), `nith` (HTTP status of /jack), `rebuild`.

## Updating Nitter
In `pkgs/nitter.nix`, set `rev`, `hash` (`nix flake prefetch github:zedeus/nitter/<rev>`)
and the `version` date. If `nitter.nimble`'s `requires` changed, generate a new lock
file with `nim_lk` and set `lockFile`.

## Rollback
`pct shutdown 810`, then `pct start 109`, `pct set 109 --onboot 1`, and
`pct exec 109 -- systemctl enable --now nitter`. CT 109 still has .210.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
