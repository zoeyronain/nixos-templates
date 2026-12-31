# dtrack — NixOS + Home Manager

Dependency-Track 5.2 in a Proxmox LXC: the inventory of every NixOS host (one
CycloneDX SBOM per host, uploaded by the admin machine) and vulnerability alerts for
it (a daily summary by e-mail and in Discord; known-exploited vulnerabilities at once).

```
flake.nix                       nixos-26.11 + home-manager release-26.11, host `dtrack`
hosts/dtrack/                   base system, admin user, sshd; Proxmox LXC (CT 823, <dtrack-ip>)
compose/docker-compose.yml      the containers, as upstream ships them (images pinned by digest)
compose/frontend-default.conf.template   frontend nginx on 127.0.0.1:8081 (see below)
modules/dtrack-containers.nix   GENERATED from the compose file by compose2nix: never edit
modules/dtrack.nix              site values, PostgreSQL, secrets, backups, nginx, firewall
modules/gitops.nix              comin (follows `built`), sops-nix
modules/firewall.nix            firewalld, same in every template
scripts/configure-alerts.sh     e-mail + Discord alert setup (run from the admin machine)
home/default.nix                Home Manager: zsh, starship, git, d* aliases
```

## How it runs

- Two containers under podman (`podman-dtrack-apiserver`, `podman-dtrack-frontend`),
  host networking. The CT needs `features: nesting=1,keyctl=1`.
- PostgreSQL 18 from NixOS (db/role `dtrack`, scram on localhost); the role's password
  comes from `secrets/dtrack.env` (`DT_DATASOURCE_PASSWORD`) and is set by the oneshot
  `dtrack-db-password` before the containers start.
- Ports: nginx 80 (firewall: from the edge only) → `/api/` 127.0.0.1:8080 (API server),
  `/` 127.0.0.1:8081 (frontend). 9000 is the API server's health/metrics, local only.
  The frontend image's nginx also wants 8080, hence its own template on 8081.
- API heap `-Xmx3g` (`EXTRA_JAVA_OPTIONS`); the CT has 8 GiB.
- Login: authentik (OIDC, public client `dependency-track`, user provisioning on, team
  sync off). The local `admin` account stays as a fallback; its password is in Vaultwarden.

## Access (LAN only)

`https://dtrack.<lab-domain>`: edge vhost in nixos-site, `allow` LAN / `deny all`.

## State, backups, secrets

| What | Where |
|---|---|
| database | PostgreSQL (`/var/lib/postgresql`); dump nightly 03:45 to `/var/backup/postgresql` (zstd) |
| API server data (keys, caches) | `/var/lib/dtrack` → `/data` in the container |
| `secrets/dtrack.env` | `DT_DATASOURCE_PASSWORD` |
| `secrets/smtp-password` | Alertmanager's SMTP relay password (same relay) |
| `secrets/discord-webhook` | the Discord channel's webhook URL |
| `secrets/dtrack-admin-api-key` | API key of team `configure` (SYSTEM_CONFIGURATION, SECRET_MANAGEMENT) |

The upload key of team `cache-build` (BOM_UPLOAD, PROJECT_CREATION_UPLOAD) lives on
the admin machine only: `~/.config/nixos-cache-build/dtrack-api-key` (0600), and in
Vaultwarden. Neither key can read projects (no VIEW_PORTFOLIO) on purpose.

## First run (after `scripts/install-lxc.fish dtrack 823`)

1. On pve as root: `pct set 823 --features nesting=1,keyctl=1` (keyctl is root@pam only).
2. authentik → Providers → **OAuth2/OpenID**: name `dependency-track`, client type
   **Public**, client ID `dependency-track`, redirect URI (strict)
   `https://dtrack.<lab-domain>/static/oidc-callback.html`, scopes openid/profile/email,
   **signing key RSA or ECDSA**: Dependency-Track 5.2 cannot verify ML-DSA-signed tokens
   (its JWT library has no ML-DSA). Application `Dependency-Track`, slug
   `dependency-track`, bound to your user only.
3. Log in as `admin` / `admin`, set a new password (→ Vaultwarden). Log out, log in
   with authentik once (creates your user), log in as admin again and add your user to
   the **Administrators** team.
4. Administration → Access Management → Teams: create `cache-build` and `configure` with
   the permissions above, generate one API key each (shown once → Vaultwarden), then store
   them with hidden input: the cache-build key in the file above, the configure key with
   `sops encrypt --filename-override secrets/dtrack-admin-api-key --input-type binary
   --output-type binary /dev/stdin > secrets/dtrack-admin-api-key` (from `dtrack/nixos`),
   commit, merge.
5. Optional: an NVD API key (Administration → Vulnerability Sources) speeds up the NVD mirror.

## SBOMs

`scripts/sbom-upload.sh` (repo root) runs after every cache-build that moved `built`
(unit `sbom-upload-<sha>` on the admin machine): one project per host, version `nixos`,
replaced on each upload. amp's SBOM leaves out the AMP panel and the game servers' Java
(`exclude` in the script). By hand: `scripts/sbom-upload.sh [host …]`, `DRY_RUN=1` to
only generate.

**Host removed**: delete its project in the UI (Projects → the host → ⋯ → Delete),
otherwise its old findings stay in the totals.

## Alerts

```fish
. ~/projects/nixos-site/site-vars.sh
ssh zastra@$IP_DTRACK "sudo env SMTP_HOST=$MAILTRAP_HOST SMTP_PORT=$MAILTRAP_PORT \
  SMTP_FROM=$MAILTRAP_FROM SMTP_USER=$MAILTRAP_USER MAIL_TO=$EMAIL_PERSONALMAIL \
  DISCORD_USER_ID=$NAME_DISCORDUSERID ENABLE=1 bash -s" < dtrack/nixos/scripts/configure-alerts.sh
```

- Scheduled rules only cover the projects attached to them (none attached = skipped with
  "Rule has no projects configured"), so the script attaches every project; run it again
  after adding a host.
- `daily-summary-email` and `daily-summary-discord`: one summary a day (`SUMMARY_CRON`,
  default `0 15 * * *` UTC = 09:00 Central standard time, 10:00 in daylight time) of
  everything new since the last one, by host; nothing on quiet days by e-mail, while Discord posts "nothing new since the last one" so you know the check ran. E-mail uses the
  default template. Discord gets an embed for each of the first 6 hosts with the IDs
  of its Critical findings that are not suppressed (no list above 30: Discord rejects
  posts over 4096 characters per embed and 6000 in all; the counts stay complete), pinging
  `DISCORD_USER_ID`.
- `realtime-discord`: immediately, only failed BOM uploads and known-exploited (KEV)
  vulnerabilities.
- Why not an alert per finding: every version change of a vulnerable package makes
  its findings new again (one libssh2 bump on one host = 11 alerts; on all 23 hosts
  ~250), and the notification has no publish date to filter on.
- `ENABLE=1` on, `ENABLE=0` off, unset = unchanged (new rules start off). `TEST=1` sends
  a test through every rule. Safe to run again: everything is found by name and updated;
  the old per-finding rules `high-risk-email` / `all-vulns-discord` are deleted.

**Triaged findings** live in `scripts/triage-policies.sh`: one vulnerability policy per
verified group (CVEs patched in the pinned nixpkgs, upstream advisories, kernel CVEs the
6.18 stable series already fixed). Most are pinned to a package version, so they stop
matching after a version change; re-check then. KEV-listed CVEs are never suppressed.
Dry run with `MODE=LOG` (creates missing policies in log-only mode; policies that
already exist are left as they are):
`ssh zastra@$IP_DTRACK "sudo env MODE=LOG bash -s" < dtrack/nixos/scripts/triage-policies.sh`.
**Old CVEs** are suppressed automatically by the vulnerability policy
`old-cve-on-current-nixpkgs` (set by `configure-alerts.sh`): a CVE published more than two
years before the script's last run, not known-exploited, is marked False Positive and
suppressed on every host, again after each version bump. Run the script again
now and then to move the cut-off forward (`POLICY_CUTOFF=YYYY-MM-DD` to pin it). The
key's team `configure` needs `POLICY_MANAGEMENT` for this.

**False positive** (wrong CPE match, fixed in nixpkgs by a patch, not reachable): open the
finding (project → Vulnerabilities), Audit → state *Not Affected* or *False Positive*,
justification, **Suppress**. Suppressed findings leave the summaries' counts and the totals;
the decision sticks across later uploads of the same project.

## Upgrading Dependency-Track

1. Read the upstream release notes (`https://github.com/DependencyTrack/dependency-track/releases`,
   both apiserver and frontend), especially database migrations.
2. In `compose/docker-compose.yml` set the new tag **and** digest for both images
   (`podman pull ghcr.io/dependencytrack/apiserver:<tag>` / `skopeo inspect` show it).
3. Regenerate the module (command in the compose file's header), `nix fmt`, commit, PR.
4. After the deploy: `dh` (health) and `curl -s 127.0.0.1:8080/api/version`.
   If the frontend's nginx template changed upstream, diff it against
   `compose/frontend-default.conf.template` (only the `listen` line is ours).

## Checks

```bash
systemctl is-active postgresql dtrack-db-password nginx podman-dtrack-apiserver podman-dtrack-frontend
curl -s 127.0.0.1:9000/health/ready        # {"status":"UP",...}
curl -s 127.0.0.1:8080/api/version         # version 5.2.3
journalctl -u podman-dtrack-apiserver -f   # `dl`
```

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
