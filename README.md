# nixos-templates

NixOS flakes for the homelab: one folder per host, `<name>/nixos`, each with its own
`flake.nix` exposing `nixosConfigurations.<name>`. Hosts deploy themselves with
[comin](https://github.com/nlewo/comin) from this repo's `built` branch (`main`, once
`scripts/cache-build.sh` has built it into the LAN cache).

This repository is **public**. Two things keep it safe to publish:

- **Secrets** are sops-encrypted in `<name>/nixos/secrets/`, readable only by the admin
  age key and the host's own age key (recipients in `<name>/nixos/.sops.yaml`; the
  private keys are in Vaultwarden).
- **Site data** (LAN addresses, domains, e-mail addresses, the edge's nginx vhosts) lives
  in the private repo `zoeyronain/nixos-site`, which every flake takes as the input
  `site` and passes to its modules as the argument `site` (`site.ip.edge`,
  `site.domain.lab`, `site.lan.gateway`, ...). Docs use placeholders such as
  `<edge-ip>` and `nextcloud.<lab-domain>`; scripts read `site-vars.sh` from that repo.

## Layout

| Path | What |
| --- | --- |
| `<name>/nixos/` | the host's flake (hosts/, modules/, home/, scripts/) |
| `common/` | NixOS modules and packages shared by every server template, imported by relative path. An edit here changes all of them at once (`built` only moves if every host still builds) |
| `common/modules/base.nix` | what every host has: locale, Nix settings, admin user, SSH, basic tools, and the firewall, log and metrics modules below. Host files only add their own |
| `common/home/base.nix` | the admin user's shell (zsh, starship, git, a few tools); hosts add aliases and packages |
| `common/modules/gitops.nix` | comin + sops-nix wiring; each flake sets `gitops.secretsDir` |
| `common/modules/firewall.nix` | firewalld (nftables): `allowedTCPPorts`/`allowedUDPPorts` for everyone, `firewall.allowFrom` for given sources, SSH and mosh (UDP 60000-61000) from the LAN always |
| `common/modules/vector-agent.nix` | ships journald and log files to the log hub (Loki on `monitoring`, searched in Grafana, kept 14 days): `logs.files` / `logs.dockerFiles` add paths |
| `common/modules/node-exporter.nix` | host metrics on port 9101, for `monitoring` only |
| `common/modules/authentik-agent.nix` | SSH login with an authentik account, on every host except `authentik`. `authentikAgent.package` tries another version on one host |
| `<name>/nixos/.retired` | marker for a template that is no longer a host. The files stay for reference; `deploy.sh`, `cache-build.sh`, `flake-update.sh`, `bump-site.sh`, `ssh-config.sh`, `age-keys.sh` and `pull-secrets.sh` skip it |
| `<name>/nixos/secrets/` | sops-encrypted files, linked to `/var/lib/secrets/<file>` on the host |
| `scripts/age-keys.sh` | age keys in Vaultwarden + each host's `.sops.yaml` |
| `scripts/pull-secrets.sh` | collect the hosts' live secrets into sops (you run it) |
| `scripts/backup-secret.sh` | the Backblaze key of a machine's off-site backup (`authentik`, `bookstack`, `desktop`, `fluxer`, `forgejo`, `vaultwarden`): asks, tries it, writes `secrets/backup.env` (`fluxer`: `secrets/hourly-backup.env`; you run it) |
| `scripts/deploy.sh` | first deployment of a running host from this machine |
| `scripts/rollout.sh` | `deploy.sh` for every host in turn, with a health check after each |
| `scripts/install-vm.sh` | fresh install of a VM (amp, fluxer) with nixos-anywhere |
| `scripts/install-lxc.sh` | fresh Proxmox LXC from a template |
| `scripts/install-lxc.fish` | fish front end: runs `bwunlock_nixos` if the vault is locked; `--tmp` (migration address), `--start` |
| `installer/` | generic installer ISO for `install-vm.sh` (no secrets in it) |
| `scripts/cache-build.sh` | builds every host once per commit on main into the LAN cache (`cache/nixos`), then moves `built` and starts `sbom-upload.sh`; runs on the builder CT (`builder/nixos`, every 2 minutes) as user units made from `scripts/cache-build.{service,timer}` |
| `scripts/sbom-upload.sh` | one SBOM per host (sbomnix) to Dependency-Track (`dtrack/nixos`); `DRY_RUN=1` only generates |
| `scripts/flake-update.sh` | weekly PR updating every flake's inputs except `site`, with what changes per host; runs on the builder CT (Sunday 04:00), units from `scripts/flake-update.{service,timer}` |
| `scripts/ssh-config.sh` | `~/.ssh/config.d/nixos`: `Host <name>` for every template (`ssh fluxer`); hosts with the authentik Agent get `Host <name>-emrg` (admin key, break-glass) because the plain name is the authentik login in `~/.ssh/config.d/authentik`; plus the `Include` in `~/.ssh/config` |
| `scripts/bump-site.sh` | update every flake's lock after a change to nixos-site |
| `scripts/leak-check.sh` | the leak guard (git hooks + CI) |
| `flake.nix` (repo root) | dev tooling only: the Nix checks (alejandra, deadnix, statix) via git-hooks.nix; `nix fmt` formats |

## The desktop template (different from the rest)

`desktop/nixos/` is the personal bare-metal workstation (NixOS unstable, flake-parts +
import-tree "dendritic" layout, Home Manager, disko/btrfs, Hyprland (Lua) + Noctalia, CachyOS
kernel, NVIDIA open + CUDA, Steam/Lutris). It is **not** a homelab host and works differently:

- It lives in this repo like the others, but was imported without history (the old repo,
  `zoeyronain/nixos-desktop`, still has it). The leak guard, the Nix lint checks and `nix fmt`
  cover it too.
- No `site` input, no `gitops.nix` (comin), no `firewall.nix`, no `vector-agent.nix`. It is not
  built by `cache-build.sh`, rolled out by `rollout.sh` or `deploy.sh`, uploaded to
  Dependency-Track, or covered by `ssh-config.sh`.
- Secrets use sops-nix with its own `.sops.yaml` (admin key + desktop key) and a single
  `secrets/secrets.yaml`; the keys are not managed by `scripts/age-keys.sh`.
- Deployed by hand: `sudo nixos-rebuild switch --flake .#desktop`. Installed from the NixOS
  ISO with disko (see its README). Checks: `nix build .#checks.x86_64-linux.nixos-desktop`,
  `.#checks.x86_64-linux.vm-test` (QEMU boot test).

Changes to the homelab templates, scripts or this repo's tooling never touch `desktop/`
unless explicitly asked. Its README (`desktop/nixos/README.md`) is the reference.

## Setup on a new machine

```bash
gh repo clone zoeyronain/nixos-site ~/projects/nixos-site      # private
gh repo clone zoeyronain/nixos-templates ~/projects/nixOS-templates
cd ~/projects/nixOS-templates && scripts/setup-hooks.sh        # turn on the leak guard + Nix checks
```

## Keys

| Key | Where | Used for |
| --- | --- | --- |
| admin age key | `~/.config/sops/age/keys.txt`, Vaultwarden `nixos-age/admin` | reading/editing every secret |
| host age key | `/var/lib/sops-nix/key.txt` on the host, Vaultwarden `nixos-age/<name>` | sops-nix on that host |
| deploy SSH key | `~/.ssh/nixos-deploy`, Vaultwarden `nixos-deploy/ssh` | every script's SSH login (as `zastra`, or `root` on the installer and pve) |

`scripts/age-keys.sh` creates missing host keys in Vaultwarden, stores the admin and
deploy keys there if they are not yet, restores them on a new machine, and writes
each host's `.sops.yaml` (recipients: admin + host).

The keys live in a **dedicated Vaultwarden account** (folder `nixos`), not a personal
one, so a session the scripts (or an agent running them) hold opens nothing else. The
CLI keeps that account in its own profile directory, `NIXOS_BW_DIR` (default
`~/.config/bw-nixos`); `scripts/lib-vault.sh` points every `bw` call there and uses
`NIXOS_BW_SESSION` (falling back to `BW_SESSION`):

```bash
# once
BITWARDENCLI_APPDATA_DIR=~/.config/bw-nixos bw config server https://vault.<id-domain>
BITWARDENCLI_APPDATA_DIR=~/.config/bw-nixos bw login <nixos account email>
# with the bwunlock_nixos fish function: just run it, the scripts read its session
# (BW_SESSION_NIXOS or $XDG_RUNTIME_DIR/bw-session-nixos, whichever is unlocked). Or unlock for one
# command (your own BW_SESSION and bw profile are untouched)...
NIXOS_BW_SESSION="$(BITWARDENCLI_APPDATA_DIR=~/.config/bw-nixos bw unlock --raw)" scripts/age-keys.sh
# ...or for the rest of the shell
export NIXOS_BW_SESSION="$(BITWARDENCLI_APPDATA_DIR=~/.config/bw-nixos bw unlock --raw)"
```

The deploy key is authorised for the admin user by `gitops.nix` (`gitops.deployKey`) and
for root by the installer ISO. The scripts log in with it only (`ssh -F none -i
~/.ssh/nixos-deploy`), never with your other keys. A running host learns it from its
first deploy of these configs, so that one run needs `BOOTSTRAP_SSH=1` (your usual key).
For `install-lxc.sh`, add `~/.ssh/nixos-deploy.pub` to root's `authorized_keys` on pve.

Nix fetches the private `site` input with your GitHub CLI token; the scripts set
`NIX_CONFIG="access-tokens = github.com=$(gh auth token)"` for you. For plain `nix`
commands, export that yourself.

## Moving a running host to comin (once per host)

```bash
scripts/age-keys.sh <name>                            # host key + .sops.yaml
BOOTSTRAP_SSH=1 scripts/pull-secrets.sh <name>        # host secrets + nix-access-tokens
git switch -c <name>-secrets && git add <name>/nixos && git commit -m "<name>: secrets in sops"
git push -u origin <name>-secrets                     # open a PR, merge it
BOOTSTRAP_SSH=1 scripts/deploy.sh <name>              # installs the age key, switches
```

From then on comin follows main, and the host accepts the deploy key (no more
`BOOTSTRAP_SSH`). `deploy.sh <name> test` activates without making it the boot default.

## Installing a host from scratch

The host's age key goes in at install time, so its secrets work on the first boot.
It never enters the Nix store or an image.

- **VM** (amp, fluxer; `common/modules/disk.nix` holds the disko layout):
  `nix build ./installer`, boot the VM from `result/iso/*.iso`, then
  `scripts/install-vm.sh <name> <installer-address>`. It lists the disks and erases the
  `/dev/disk/by-id/...` one you confirm, then runs nixos-anywhere with the key as
  `--extra-files`.
- **LXC** (the rest): `scripts/install-lxc.sh <name> <vmid>` builds the container
  template, creates the CT on pve (stopped), writes the key into its root filesystem, and
  starts it with `START=1`. Host-specific options (mount points, devices) go in
  `EXTRA_PCT_ARGS`; see the template's README.

Both need the Bitwarden CLI unlocked; secrets must already be in the repo
(`pull-secrets.sh` from the old host, or `sops` by hand).

`pull-secrets.sh` asks once for a fine-grained GitHub token (owner zoeyronain, only
repository nixos-site, Contents: read-only). It is stored encrypted for every host as
`secrets/nix-access-tokens`, so comin on the host can fetch `site`.

After the first switch, `/var/lib/secrets/<file>` on the host is a link to the sops-nix
copy, so the services read the same values as before.

The per-template READMEs describe how each host was migrated, including the old
`rsync ... /etc/nixos` + `nixos-rebuild` workflow; once a host runs comin, its
`/etc/nixos` copy is no longer used.

## Day to day

- **Merging**: a PR with the `automerge` label, opened by the repo owner, merges itself
  once every `leak-check` run on its head commit passes (`.github/workflows/automerge.yml`;
  nixos-site has the same). Leave the label off to review and merge by hand.
- **Two Git servers**: the home Forgejo (`forgejo/nixos/README.md`) holds the same `main`,
  with its own checks and `automerge`, and is kept level with GitHub in both directions after
  each push and every 15 minutes. Hosts still deploy from GitHub. Merge on one side at a time:
  if both sides get their own commits, the sync stops and says what to do. In a fresh clone,
  make `git push` reach both with `git remote set-url --add --push origin <address>`, once for
  each server's address.
- **Change a host**: edit, commit, push (merge to main). `scripts/cache-build.sh` on
  the builder CT (`builder/nixos`) builds every host's system for the commit into the LAN cache
  (`cache/nixos`), then moves the `built` branch to it; comin on each host follows
  `built`, polls every 60 s, downloads the system and switches (`journalctl -u comin -f`
  to watch). Roughly: build time on the builder + a minute. A commit that does
  not build never reaches `built`; while the builder is down nothing deploys
  (`scripts/deploy.sh <name>` still does). Build log on the builder: `hl` (the alias for
  `journalctl _SYSTEMD_USER_UNIT=cache-build.service -f`). Monitoring alerts when `built`
  stays behind `main` for 2 hours or the builder's status goes stale
  (`monitoring/nixos/modules/builder-alerts.yml`).
  They also report a host that stays behind: comin could not evaluate, build or fetch, is down
  or suspended, or a switch left a failed service
  (`monitoring/nixos/modules/host-update-alerts.yml`).
- **Vulnerabilities**: every host's packages are in Dependency-Track (`dtrack/nixos/README.md`):
  after each move of `built`, cache-build uploads fresh SBOMs (on the builder:
  `journalctl _SYSTEMD_USER_UNIT='sbom-upload-*.service'`).
  One daily summary of new findings comes by e-mail and in Discord; known-exploited (KEV)
  vulnerabilities and failed uploads are posted in Discord right away.
- **Updates**: on Sunday 04:00 `scripts/flake-update.sh` opens (or refreshes) one PR from
  `flake-update` with every flake's inputs updated except `site`: the NixOS version,
  changed packages and their hosts, closure sizes, full `nvd diff` per host. Draft while a
  host fails to build; never `automerge`. Review, merge, and cache-build deploys it as usual.
  On the builder it is defined in `builder/nixos/modules/builder.nix`. On another machine,
  install once:
  ```fish
  git clone https://github.com/zoeyronain/nixos-templates ~/.cache/nixos-flake-update/repo
  ln -s ~/.cache/nixos-flake-update/repo/scripts/flake-update.{service,timer} ~/.config/systemd/user/
  systemctl --user daemon-reload; and systemctl --user enable --now flake-update.timer
  ```
  Run now: `systemctl --user start flake-update`; log: `journalctl --user -u flake-update`.
  **One host at a time** (used 2026-12-18 while the timer was down): `HOSTS=<name> DRY_RUN=1
  scripts/flake-update.sh` writes the list for that host to `~/.cache/nixos-flake-update/pr-body.md`.
  Then on a branch `flake-update-<name>`, `nix flake update <every input except site>` in
  `<name>/nixos`, build the host's `toplevel`, bump its pinned services (below), push, and
  open the PR with that list; label `automerge` (the leak-check gates it, not nix-checks, so
  build locally first). Leave `automerge` off while a state-holding service (Elasticsearch,
  Fluxer) needs a snapshot first; add it after.
  **In groups** (used 2027-01-02): still one PR per host, but up to three hosts merge and
  deploy together, and the next group waits until all three run the new system without
  failed services. Label the PRs one after another: labelling many at once fails with "Base
  branch was modified". Keep the DNS servers (technitium, pihole) in different groups, and
  amp last and alone: a CachyOS kernel bump is compiled on the builder. Everything loads pve,
  which also runs the game servers, so ask first when people are playing.
  **Free space first**: a nixpkgs bump puts 2 to 5 GB of new packages next to the running
  system. With less than about 5 GB free, grow the disk before merging (`pct resize <vmid>
  rootfs 32G` on pve, works while the CT runs).
  **Pinned services** are not in nixpkgs or are held back; the flake bump does not move them:

  | Host | Pin | File |
  |---|---|---|
  | amp | none since 2026-12-24: `ampinstmgr` comes from the `nix-amp` input. If that lags, override its version + `.deb` `hash` (CubeCoders' apt `Packages` index); after a version change run `sudo -u amp -H ampinstmgr --UpgradeAll` (restarts running instances; the panel's update button cannot work) | `modules/amp.nix` |
  | authentik | server and ldap images, version + digest | `modules/authentik.nix` |
  | bookstack | BookStack version + `hash`, `vendorHash` | `modules/bookstack.nix` |
  | desktop | Betterbird `version` + `hash` (mail, so check it for security fixes), Waterfox `version` + `hash` | `modules/apps/{betterbird,waterfox}.nix` |
  | dtrack | apiserver and frontend images, tag + digest | `modules/dtrack-containers.nix` |
  | elasticsearch | version + tarball `hash` | `pkgs/elasticsearch.nix` |
  | fluxer | image `tag` (arcane agent runs `:latest`) | `modules/fluxer.nix` |
  | forgejo | git.gay's Forgejo fork: `version`, `rev`, source `hash`, `npmDepsHash` (steps in the file) | `pkgs/forgejo.nix` |
  | every host except authentik | authentik agent `version` + four hashes: 0.83.0 (0.80.0 breaks joins; a fresh join was tested with 0.83.0) | `common/pkgs/authentik-agent.nix` |
  | monitoring | Orb sensor version + `hash` | `pkgs/orb.nix` |
  | media | Unpackerr (`arr.nix`), Plex (`media.nix`), ffmpeg 9.1 (`ffmpeg.nix`) | `modules/` |
  | nitter | upstream commit `rev` + `hash` | `pkgs/nitter.nix` |
  | technitium | netboot.xyz `version` + three boot-file hashes | `modules/tftp.nix` |
  | trek | TREK version + `hash`, `npmDepsHash` | `pkgs/trek.nix` |
  | twingate-connector | `.deb` version, URL, `sha256` (Twingate's apt `Packages` index) | `pkgs/twingate-connector.nix` |

  To bump one: change the version, put `lib.fakeHash` in the hashes, build, copy the hashes
  nix reports (prebuilt pieces: `nix store prefetch-file <url>`; registry images:
  the `docker-content-digest` header of the manifest). The `desktop` template has its own
  copy of the authentik agent (`modules/apps/_authentik-agent.nix`) and its own pins: Waterfox
  (`apps/waterfox.nix`), Gearshift (`apps/_gearshift.nix`, our fork), YouTube Music
  (`apps/_ytmdesktop.nix`), Lucid (`gaming/lucid.nix`), `zensmu` (`hardware/ryzen-smu.nix`) and
  `uhwmon` (`hardware/uhwmon.nix`), all under `modules/`.
  **The desktop** is not in the builder's weekly flake-update (building it starved pve), so it is updated by hand when asked (PR #216, 2026-12-19): branch
  `flake-update-desktop`, `nix flake update <every input except site>` in `desktop/nixos`,
  build `.#nixosConfigurations.desktop.config.system.build.toplevel`, PR with `automerge`,
  then `nrs` after the merge. Tools nixpkgs ships cannot update themselves (`agy update`
  fails: the Nix store is read-only); they move with the flake bump.
- **Change a secret**: `sops <name>/nixos/secrets/<file>` (for whole-file secrets:
  `sops edit --input-type binary --output-type binary <file>`), commit, push. To restart
  a service when its secret changes, list it in `gitops.restartUnits` in the host's config.
- **Re-pull secrets** from a host (e.g. after changing one there): `scripts/pull-secrets.sh <name>`;
  unchanged files are left alone.
- **Change site data**: edit `site.nix` (or a vhost) in nixos-site, `./gen-vars.sh`,
  commit, push; then `scripts/bump-site.sh` here, commit the locks, push. If
  `denylist.txt` changed: `gh secret set LEAK_DENYLIST -R zoeyronain/nixos-templates < ~/projects/nixos-site/denylist.txt`.
- **Reinstalled host**: nothing to re-key; the host gets the same age key from
  Vaultwarden. To rotate a host's key, delete `nixos-age/<name>` in Vaultwarden, run
  `scripts/age-keys.sh <name>` (new key, re-keys the secrets), commit, then put the new
  key on the host (`sudo rm /var/lib/sops-nix/key.txt` there, then `scripts/deploy.sh <name>`).

## Leak guard

`scripts/leak-check.sh` runs on every commit (`pre-commit`), on every push for each
pushed commit (`pre-push`), and in CI over all files and the full history. It refuses:

- plaintext-secret file types (`.env`, `*.key`, `*.pem`, `*.ini`, sqlite, ...) outside `secrets/`;
- anything in `secrets/` that is not sops-encrypted;
- site values from the private denylist (LAN prefix, domains, e-mails), also regex-escaped;
- other e-mail addresses (noreply/example addresses are fine);
- files over 5 MB, and anything gitleaks recognises as a credential.

Findings show only the file, line and rule, never the matched text. GitHub secret
scanning and push protection are enabled on the repository as a further, server-side
check. `.gitignore` is deny-by-default: only `<name>/nixos/`, `scripts/` and the repo
tooling can be added, so local leftovers (edge's old-server copies, keys, notes) stay out.

## Lint

The root `flake.nix` defines the Nix checks with
[git-hooks.nix](https://github.com/cachix/git-hooks.nix):
[alejandra](https://github.com/kamadorueda/alejandra) (format),
[deadnix](https://github.com/astro/deadnix) (unused code) and
[statix](https://github.com/molybdenumsoftware/statix) (lints; settings in
`statix.toml`, where `repeated_keys` is off because dotted keys such as
`home.username = …;` are the normal style here). That flake is tooling only; the hosts
stay separate flakes with their own locks.

- `pre-commit` runs them on the staged files after the leak check (`nix run .#hooks`).
  git-hooks.nix's own hook installer is off, so `.githooks` stays the hooks dir.
- CI (`.github/workflows/lint.yml`) runs `nix flake check` on every push and pull request.
- `nix fmt` formats the repo; `nix run .#hooks -- --all-files` runs every check on
  every tracked file. New files must be `git add`ed before the checks see them.
- To add a tool, enable its hook in `flake.nix` (`hooks.<name>.enable = true;`).
