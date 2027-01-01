# thelounge — NixOS + Home Manager (The Lounge web IRC client)

https://thelounge.<lab-domain> (edge CT 802 -> **<thelounge-ip>:9000**). Runs as CT 815 (tag
`mcp-managed`), replacing the community-script CT 105 since 2026-12-04.

```
flake.nix                      nixos-26.11 + home-manager release-26.11, host `thelounge`
hosts/thelounge/               base system, admin user, sshd; Proxmox LXC (CT 815)
modules/thelounge.nix          services.thelounge (nixpkgs 4.5.2) + CT 105's settings
home/default.nix               Home Manager: zsh, starship, git, tl* aliases
scripts/migrate-thelounge.sh   create CT 815 / seed uploads / cut over from CT 105 (done)
```

## Using it
- Private instance: users `amy`, `nyz`, `zoey` (`users/*.json`). Add one with
  `sudo -u thelounge thelounge add <name>`; list them with `tlu`.
- Aliases: `tll` (log), `tlr` (restart), `rebuild`.

## What is where
- **Nix (`modules/thelounge.nix`)**: everything CT 105 changed from the defaults: reverse proxy,
  link previews stored locally, file uploads (4 GB, `https://thelounge.<lab-domain>/uploads/`).
  `config.js` is generated and linked in at each start; don't edit it on the box.
- **`/var/lib/thelounge`** (back this up, about 13 GB): `users/` (accounts, networks, password
  hashes), `logs/<user>.sqlite3` + text logs, `uploads/` (11 GB), `storage/` (preview images),
  `vapid.json` (web push keys), `packages/` (plugins: giphy, prism; themes: zenburn,
  zenburn-monospace; nixpkgs no longer packages Lounge plugins, so they're managed with
  `sudo -u thelounge thelounge install|uninstall <pkg>`).
- giphy reads `$HOME/.thelounge/packages/giphy.json`; HOME is the data dir and `.thelounge` links
  back to it, so it finds the copied `packages/giphy.json`.
- **authentik Agent (`common/modules/authentik-agent.nix`, `common/pkgs/authentik-agent.nix`)**: pilot of SSH
  login with an authentik account (certificate from authentik, no password; the admin's own key
  stays as break-glass). `ak-sysd` + the sshd `AuthorizedKeysCommand` + the NSS module; members
  of the authentik group `homelab-admins` get passwordless sudo. The package repackages the
  upstream prebuilt release (nixpkgs' Rust is older than upstream's); bump version and the three
  hashes together. The host joins once, when `secrets/authentik-agent-enroll.env` exists (sops,
  content `AK_SYS_INSECURE_ENV_TOKEN=<enrollment token from the authentik Agent connector>`);
  check with `sudo ak-sysd troubleshoot check`.

## Deploy
```sh
rsync -a --delete --rsync-path='sudo rsync' --chown=root:root ./ zastra@<thelounge-ip>:/etc/nixos/
ssh zastra@<thelounge-ip> sudo nixos-rebuild switch --flake /etc/nixos#thelounge
```

## Migration (done 2026-12-04)
- **Live data was `/home/zastra/.thelounge`**, not `/etc/thelounge`. CT 105 ran The Lounge by hand
  from a login shell as zastra (the systemd unit had failed). `/etc/thelounge` and
  `~/.thelounge/thelounge` were stale copies from 2026-11-19 and were left behind.
- **Downgrade 4.6.0-pre.2 -> 4.5.2.** The pre-release had moved the message DBs to schema
  `1784073600000` (adds `messages.msgid`), which 4.5.2 refuses. The script applied the rollback
  steps stored in each DB (drop `msgid_idx` + `msgid`) and set the schema to `1780272000000`, as
  The Lounge's own downgrade does. Rehearsed first; 4.5.2 accepted it. Messages kept: amy 1,765,540,
  zoey 1,329,107, nyz 78,353. When nixpkgs ships 4.6, it migrates them forward again on start.
- Steps: `create` (CT 815 on the temporary .61), `seed` (uploads while CT 105 ran), `cutover`
  (stop, copy the rest, check every file arrived with the same size, downgrade, start, CT 105
  shut down with onboot=0, CT 815 moved to .134).
- Rollback: `pct stop 815; pct set 815 --onboot 0; pct set 105 --onboot 1; pct start 105`, then
  start The Lounge on CT 105 as zastra. CT 105 still has its own (un-downgraded) data; anything
  said on CT 815 since is only there. CT 105 is outside 800–899: delete it by hand when sure.
