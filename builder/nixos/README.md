# builder

Always-on NixOS Proxmox LXC (CT 825, `<builder-ip>`) that runs the two jobs the admin
machine's systemd user timers used to run, because that machine is not on overnight:

| Unit (user `builder`) | When | What |
|---|---|---|
| `cache-build` | every 2 minutes | `scripts/cache-build.sh`: builds every host's system for a new `main` commit, copies them into the LAN cache (`cache/nixos`), moves `built`, starts the SBOM upload |
| `flake-update` | Sunday 04:00 | `scripts/flake-update.sh`: the weekly input update PR |

The units are the same as `scripts/*.service` and `*.timer`, defined in `modules/builder.nix`
as system-wide user units (`ConditionUser=builder`; the user lingers, so they run without a
login). Each run first makes sure the script clone exists and pulls the private
`nixos-site` clone (`~/projects/nixos-site`, for `site-vars.sh`).

Logs: `journalctl _SYSTEMD_USER_UNIT=cache-build.service -f` (aliases `hl` and `hf`).
Run now: `sudo -u builder XDG_RUNTIME_DIR=/run/user/$(id -u builder) systemctl --user start cache-build`.

## Secrets (`secrets/`, sops; never printed)

| File | Content |
|---|---|
| `gh-env` | `GH_TOKEN=<fine-grained token>` for nixos-templates only (Contents and Pull requests: read and write). One level applies to all selected repositories, so it cannot also cover the private site repo |
| `nix-access-tokens` | `access-tokens = github.com=<token>` with read access to nixos-site: the site clone, and Nix's fetch of the private `site` input (the wrapper puts it in `NIX_CONFIG` after the script's own token, so it wins) |
| `nixos-deploy` | private half of the deploy SSH key (logs in to the cache CT) |
| `dtrack-api-key` | Dependency-Track team `cache-build` key (SBOM upload) |
| `authentik-agent-enroll.env` | authentik Agent enrolment token |

Rotating the GitHub token: `sops secrets/gh-env`-style re-encrypt of a `GH_TOKEN=` line, merge,
comin deploys it; the next run uses it.

## Install

```
IP=<builder-ip> CORES=8 MEMORY=20480 SWAP=0 DISK=256 START=1 scripts/install-lxc.sh builder 825
```

20 GiB RAM (the CachyOS kernel link is the peak; 2 parallel jobs), 256 GiB disk (store plus
14 days of generations; Nix collects garbage below 20 GiB free), no swap (the CTs are pinned
to one CCD).

## Notes

- The scripts run from a clone of `main`, so a merged change to them runs here unattended
  with the token and the deploy key.
- Nothing alerts when it stops building (a failing unit shows only in the journal); `built`
  not moving is the symptom.
- Only one machine may run these timers: stop the admin machine's `cache-build.timer` and
  `flake-update.timer` first.
