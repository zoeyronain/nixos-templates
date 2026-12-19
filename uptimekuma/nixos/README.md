# uptimekuma — NixOS + Home Manager (Uptime Kuma)

Replaces the Debian community-script CT 122. Runs as CT 807 at **<uptimekuma-ip>**, the same IP
CT 122 had.

```
flake.nix                      nixos-26.11 + home-manager release-26.11, host `uptimekuma`
hosts/uptimekuma/              base system, admin user, sshd; Proxmox LXC (CT 807)
modules/uptime-kuma.nix        Uptime Kuma 2.5 (nixpkgs), SQLite, :3001
home/default.nix               Home Manager: zsh, starship, git, uk*/bzl aliases
scripts/migrate-uptimekuma.sh  stop old, stream the data dir, start new
```


## State
`/var/lib/private/uptime-kuma` holds `kuma.db`, uploads and screenshots. The NixOS module runs Uptime
Kuma as a DynamicUser, so that's where the data lives. The service doesn't start without `kuma.db`,
which keeps a fresh "create admin" page from ever being exposed.

## Not carried over
- avahi
- the Fleet `orbit` agent

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
