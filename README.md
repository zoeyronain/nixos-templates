# nixos-templates

NixOS flakes for the homelab: one folder per host, `<name>/nixos`, each with its own
`flake.nix` exposing `nixosConfigurations.<name>`. Hosts deploy themselves with
[comin](https://github.com/nlewo/comin) from this repo's `main` branch.

This repository is **public**. Two things keep it safe to publish:

- **Secrets** are sops-encrypted in `<name>/nixos/secrets/`, readable only by the admin
  age key and the host's own SSH host key (recipients in `<name>/nixos/.sops.yaml`).
- **Site data** (LAN addresses, domains, e-mail addresses, the edge's nginx vhosts) lives
  in the private repo `zoeyronain/nixos-site`, which every flake takes as the input
  `site` and passes to its modules as the argument `site` (`site.ip.edge`,
  `site.domain.lab`, `site.lan.gateway`, ...). Docs use placeholders such as
  `<edge-ip>` and `nextcloud.<lab-domain>`; scripts read `site-vars.sh` from that repo.

## Layout

| Path | What |
| --- | --- |
| `<name>/nixos/` | the host's flake (hosts/, modules/, home/, scripts/) |
| `<name>/nixos/modules/gitops.nix` | comin + sops-nix wiring, identical in every template |
| `<name>/nixos/secrets/` | sops-encrypted files, linked to `/var/lib/secrets/<file>` on the host |
| `scripts/pull-secrets.sh` | collect the hosts' live secrets into sops (you run it) |
| `scripts/deploy.sh` | first deployment of a host from this machine |
| `scripts/bump-site.sh` | update every flake's lock after a change to nixos-site |
| `scripts/leak-check.sh` | the leak guard (git hooks + CI) |

## Setup on a new machine

```bash
gh repo clone zoeyronain/nixos-site ~/projects/nixos-site      # private
gh repo clone zoeyronain/nixos-templates ~/projects/nixOS-templates
cd ~/projects/nixOS-templates && scripts/setup-hooks.sh        # turn on the leak guard
```

You need the admin age key at `~/.config/sops/age/keys.txt` to read or change secrets.
Nix fetches the private `site` input with your GitHub CLI token; the scripts set
`NIX_CONFIG="access-tokens = github.com=$(gh auth token)"` for you. For plain `nix`
commands, export that yourself.

## Moving a host to comin (once per host)

```bash
scripts/pull-secrets.sh <name>          # host secrets + .sops.yaml + nix-access-tokens
git add <name>/nixos && git commit -m "<name>: secrets in sops" && git push
scripts/deploy.sh <name> test           # optional dry run on the host
scripts/deploy.sh <name>                # switch; from now on comin follows main
```

`pull-secrets.sh` asks once for a fine-grained GitHub token (owner zoeyronain, only
repository nixos-site, Contents: read-only). It is stored encrypted for every host as
`secrets/nix-access-tokens`, so comin on the host can fetch `site`.

After the first switch, `/var/lib/secrets/<file>` on the host is a link to the sops-nix
copy, so the services read the same values as before.

The per-template READMEs describe how each host was migrated, including the old
`rsync ... /etc/nixos` + `nixos-rebuild` workflow; once a host runs comin, its
`/etc/nixos` copy is no longer used.

## Day to day

- **Change a host**: edit, commit, push. comin polls every 60 s, then builds
  `<name>/nixos` on the host and switches (`journalctl -u comin -f` to watch). A
  commit that changes several templates rolls out to each of those hosts.
- **Change a secret**: `sops <name>/nixos/secrets/<file>` (for whole-file secrets:
  `sops edit --input-type binary --output-type binary <file>`), commit, push. To restart
  a service when its secret changes, list it in `gitops.restartUnits` in the host's config.
- **Re-pull secrets** from a host (e.g. after changing one there): `scripts/pull-secrets.sh <name>`;
  unchanged files are left alone.
- **Change site data**: edit `site.nix` (or a vhost) in nixos-site, `./gen-vars.sh`,
  commit, push; then `scripts/bump-site.sh` here, commit the locks, push. If
  `denylist.txt` changed: `gh secret set LEAK_DENYLIST -R zoeyronain/nixos-templates < ~/projects/nixos-site/denylist.txt`.
- **New host key** (reinstalled host): `scripts/pull-secrets.sh <name>` rewrites
  `.sops.yaml` and re-keys the existing secrets.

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
