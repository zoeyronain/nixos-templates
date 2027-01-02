# fluxer: Fluxer (chat.<mc-domain>) + bots on NixOS (VM 813)

NixOS replacement for the Fluxer side of VM 117 (Ubuntu 26.04, <fluxer-old-ip>).
VM 813 (`fluxer`, **<fluxer-ip>**, tag `mcp-managed`) runs everything except
**chat.<chat-domain>**, which stays on VM 117 (so VM 117 keeps .171).

Follows https://docs.fluxer.com/operator/platforms/nixos/ (one container, pinned
image, settings file outside the Nix store), but on **rootless Docker** (user
`apps`, uid 2000) with `docker compose` instead of Podman.

**Fluxer is run only by `docker compose`.** rexctl does not work on NixOS and is
not used here: no `rexctl` upgrades, backups or `migrate --undo`. Everything goes
through the compose project (`appc fluxer ...`, unit `compose-fluxer`) and
`fluxerd` inside the container. VM 117 was switched the same way on 2026-12-04
(one container from `~/fluxer-container`, also plain compose; no rexctl there).

| Project        | What                                | Ports on .99                    |
|----------------|-------------------------------------|---------------------------------|
| fluxer         | Fluxer `2026.1204.133614`, proxy mode | 8080 (edge .57 only), 7881/tcp + 7882/udp (voice, public) |
| fluxy          | fluxy bot + web + mongo 8           | 4000 (LAN)                      |
| bifrost        | bifrost bridge + postgres 16        | 9092 (LAN)                      |
| pluralkit      | PluralKit bot, API, web dashboard + redis | 5000, 8090 (edge .57 only) |
| fishingbucket  | FishingBucket (`~/FishingBucket`, the running one) + website (Node, proxies the API) | 3000, 5005 (LAN) |
| sentinel       | altcha sentinel 1.41.1              | 8088 (LAN)                      |
| arcane         | Arcane edge agent (rootless socket) | -                               |

Not carried over: `~/FishingBucket-bot` (newer checkout, crash-loops on
`Command 'upload cdn' not found`), `~/PluralKit-old`, the `hello-world` container,
and the old multi-container stack. Its containers (`fluxer-<part>-1`) are stopped
on VM 117 with its `fluxer_*` volumes; compose lists them as orphans of the
`fluxer` project, so never run `up --remove-orphans` there until you mean to drop them. With no rexctl there is no `migrate --undo`: the way
back is VM 117's `~/fluxer-container` compose project or a `fluxerd backup`.

**Status: cut over 2026-12-04 (~19:31–19:42 UTC).** Fluxer and every bot run on
.99 (`apps.live = true`); the edge points chat, fluxy, bifrost and FishingBucket
(blahajproxy :3000, blahajapi :5005) at .99. On VM 117 the moved containers are
stopped with restart=no (also the crash-looping `fishingbucket` from
`~/FishingBucket-bot`); only the `estrogen-*` stack (chat.<chat-domain>) runs there.
Still to do by hand: router forward of 7881/tcp + 7882/udp to .99 (voice), the
admin Voice Servers check, and a first `bk` (see Open items).

## Layout
- `flake.nix`: nixos-26.11, home-manager, sops-nix.
- `hosts/fluxer/`: base system, static .99, VMA settings (OVMF, 8 cores, 12 GB,
  disk `virtio0` 96 G). `apps.live = false` until cutover.
- `modules/apps.nix`: user `apps` (linger, subuids 200000+), rootless dockerd,
  `apps.secrets` (sops -> `/run/secrets/<name>`, only declared once the file
  exists) and `apps.projects` (compose project -> user unit `compose-<name>`,
  skipped while its secrets are missing). Helpers: `appc <project> <compose args>`,
  `appsdocker <docker args>`. firewalld on nftables (`common/modules/firewall.nix`).
- `modules/fluxer.nix`: the Fluxer compose file (generated), non-secret overrides
  (`FLUXER_EDGE_MODE=proxy`, upgrade hint).
- `modules/bots.nix`: the bots' projects; their `.env`/`config.json` are links to
  sops files. FishingBucket's config is owned by uid 200999 (= container uid 1000).
- `modules/backup.nix`: nightly `apps-backup.service`/`.timer` -> B2.
- `secrets/` (sops, recipients in `.sops.yaml`: your age key + VM 813's host key):
  `fluxer.env`, `fluxy.env`, `bifrost.env`, `pluralkit-config.json`, `pluralkit.env`,
  `fishingbucket-config.json`, `arcane.env`, `backup.env`.
- `scripts/import-secrets.sh`: VM 117 -> sops, plaintext only in a pipe.
- `scripts/copy-apps.sh`: `code` (from `~/projects/<dir>` here; sentinel from VM 117),
  `images` (done 2026-12-04), `build` (rebuild fluxy/pluralkit/fishingbucket on .99
  from the copied code), `data <app...>` (cutover). The bots' code in `~/projects`
  is newer than what VM 117 runs (see "Bot code updates"): run `code` + `build`
  again after any change there.

Rootless notes: container root = `apps`; container uid N = host 200000+N-1
(Fluxer's 65532 -> 265531). Published ports go through rootlesskit on the host, so
the host firewall applies and client IPs are kept (slirp4netns + builtin driver).

rootlesskit copies up `/run` when apps' dockerd starts: paths that did not exist
then are missing inside its mount namespace. Bind mounts of `/run/secrets/...`
(PluralKit's `config.json`, FishingBucket's config) then fail with
`mkdir /run/secrets: file exists`. `env_file`s are fine (compose reads them, not
dockerd). Fix: `sudo systemctl --user -M apps@ restart docker` (restarts all
containers). Only needed when `/run/secrets` first appears; at boot sops-nix runs
before the user manager, and later secret changes resolve through the live links.

## Deploy
```sh
rsync -a --delete --rsync-path='sudo rsync' --chown=root:root ./ zastra@<fluxer-ip>:/etc/nixos/
ssh zastra@<fluxer-ip> sudo nixos-rebuild switch --flake /etc/nixos#fluxer
```
Fluxer upgrade (compose only, no rexctl): change `tag` in `modules/fluxer.nix`,
deploy. The deploy restarts every compose unit that changed (seen 2027-01-02), so Fluxer is offline for
a moment then; `sudo systemctl --user -M apps@ restart compose-fluxer` does it by hand. Check with `appc fluxer ps` and
`appc fluxer logs -f`. A NixOS rollback does not roll back Fluxer's database;
restore with the command the older release logs.

New VM image: `nix build .#nixosConfigurations.fluxer.config.system.build.VMA`,
copy to `/var/lib/vz/dump/vzdump-qemu-813-<date>.vma.zst`, `qmrestore ... 813
--storage local-lvm`, then: delete ide2, `--net0 virtio,bridge=vmbr0` (the image
has a zero MAC), add efidisk0, `--boot order=virtio0`, resize virtio0, tag.

## Database
Fluxer and PluralKit use the shared PostgreSQL server (`../../postgres/nixos`), connected by `modules/postgres-home.nix`
with the addresses in `secrets/postgres-home.env`. Query them: `sudo pg-home fluxer psql`, `sudo pg-home pluralkit psql`.
- Both apps also start on an empty database and look healthy, but are new and without users. Their units therefore wait
  for the server (up to 15 minutes) and refuse to start when `fluxer_kv` has fewer than 1000 rows or `systems` none.
- `fluxerd backup`, `restore` and `postgres-upgrade` leave the database out. Dump it before every Fluxer upgrade:
  `sudo systemctl start apps-backup`. That also pauses Fluxer for a moment.
- Moved with `sudo postgres-move move`. The old databases are stopped and kept (containers `fluxer-db` and
  `pluralkit-db-1`, volumes `fluxer-db` and `pluralkit_db_data`). `sudo postgres-move back` uses them again and LOSES
  everything written since; revert the commit of the switch as well, or a reboot goes forward again.
- A new server makes a new certificate authority: copy its `ca.crt` to `files/postgres-ca.crt`.

## Backups (apps-backup.timer, 03:30 daily)
age-encrypted to your admin key (`age165rx…scvd9ae`), streamed with rclone to
`s3://<fluxer-backup-bucket>/fluxer/<UTC stamp>/` on B2 (`s3.us-east-005`), 30-day
retention: `fluxer-db.pgdump` (the database), `fluxer.tar.zst.age` (`fluxerd backup`: search index, settings and keys; it
pauses Fluxer while it is written to the disk, not during the upload; uploads already live in B2),
`pluralkit.pgdump`, `bifrost.pgdump`, `fluxy-mongo.archive.gz`, volume tars,
FishingBucket `data/`+`runtime/`. Parts that aren't running are skipped.
Credentials: Fluxer's B2 key (`secrets/backup.env`). Needs the bucket to exist and
that key to be allowed to write it. Turn on a B2 lifecycle rule ("keep only the
last version") so deleted copies don't linger as hidden versions.

An hourly backup is prepared, not built: `secrets/hourly-backup.env` has its key (`scripts/backup-secret.sh fluxer`).

Run now: `sudo systemctl start apps-backup; journalctl -u apps-backup` (alias `bk`).
Restore Fluxer: `age -d -i ~/.config/sops/age/keys.txt fluxer.tar.zst.age > f.tar.zst`,
`appc fluxer stop`, `appc fluxer run --rm -T fluxer restore - < f.tar.zst`. Then the database, `fluxer-db.pgdump.age` of the
same folder decrypted to `db.pgdump`: empty it with
`sudo pg-home fluxer psql -c 'drop owned by current_user cascade'` (not `--clean`, which fails on an extension), then
`sudo pg-home fluxer pg_restore --no-owner --no-acl --no-comments --exit-on-error --single-transaction -d fluxer db.pgdump`, and `appc fluxer up -d`. Backups from before
fluxer-db existed have the dump inside the archive, `postgres/fluxer.dump`; `restore` refuses those while
`FLUXER_POSTGRES_URL` is set, so start from a volume restored without it.

## Before cutover (no downtime)
1. `./scripts/import-secrets.sh` (you run it: `! ./scripts/import-secrets.sh`).
2. Create the private B2 bucket `<fluxer-backup-bucket>` (or change `bucket` in
   `modules/backup.nix`), deploy, and run `bk` once: with nothing running it only
   tests credentials + bucket access (the prune step).

## Cutover (downtime; do the steps in order)
**Fluxer** (offline from d to f):
a. DONE 2026-12-04 (2026.1203.43445 update): VM 117 moved to a single container.
b. DONE: VM 117 runs Fluxer with plain `docker compose` from `~/fluxer-container`
   (container `fluxer-fluxer-1`, volume `fluxer-data`, 3.3 G; healthy, site OK
   through the edge). The old containers are stopped and kept; rexctl is not used.
c. DONE 2026-12-04: `tag` in `modules/fluxer.nix` matches `~/fluxer-container/compose.yaml`
   (`2026.1204.133614` on both since the 2026-12-04 upgrade, image already on .99) and `secrets/fluxer.env` was imported
   from `~/fluxer-container/fluxer.env` (proxy mode, trusted proxy .57, bind
   `0.0.0.0:8080`). Deploy. If VM 117 is updated again first, re-check the tag and
   re-run `./scripts/import-secrets.sh fluxer`.
d. VM 117 (in `~/fluxer-container`): safety copy
   `docker compose exec -T fluxer fluxerd backup --out - > ~/fluxer-final.tar.zst`,
   then `docker compose stop` and `docker update --restart=no fluxer-fluxer-1`.
e. Copy the volume (Fluxer stopped on both sides; owners kept):
   `ssh vm117 "docker run --rm -v <volume>:/v:ro alpine:3 tar -C /v --numeric-owner -cf - ." | ssh .99 "appsdocker run --rm -i -v fluxer-data:/v alpine:3 tar -C /v --numeric-owner -xpf -"`
   (`<volume>` = `fluxer-data`, as named in `~/fluxer-container/compose.yaml`). Or restore the
   step-d backup: `appc fluxer run --rm -T fluxer restore - < fluxer-final.tar.zst`.
f. `sudo systemctl --user -M apps@ start compose-fluxer`; `fxd health` -> `ready`.
g. Edge (CT 802, <edge-ip>, its own flake in `../../edge/nixos`): in
   `edge/nixos/nginx/conf.d/chat.<mc-domain>.conf` set `proxy_pass http://<fluxer-ip>:8080;`
   and drop the dead `/livekit-default-server-1` block, then rebuild the edge.
   (Static IP, set in the CT config; if it ever changes, update `edge` in `modules/fluxer.nix`.)
   Router: forward 7881/tcp and 7882/udp to .99.
Steps d-g DONE 2026-12-04 at 2026.1204.133614 (final backup on VM 117:
`~/fluxer-final.tar.zst`, 465 MB, `restore --check` OK; volume copy 3.37 GB, sizes
match). Router forward (end of g) and h are left.
h. Check messages, uploads, voice. Search keeps its index with the volume copy;
   after a backup restore, use admin "Search Index" -> "Reindex everything".

**Bots since 2026-12-22:** PluralKit, FishingBucket and its website run the
`remove-discord` branches of the user's forks (checkouts `~/projects/<name>-no-discord`).
To update one: build on the desktop, `docker save` | `sudo appsdocker load` with the
compose image names, sync the source to `/srv/apps/<name>` (keep `.git`, `.env`,
`config.json`, `config_public.json`, `data`, `runtime`), then
`appc <project> up -d --no-build`. The website has its addresses built in from
`config_public.json`, which now also needs `"s3": false`.
- PluralKit's dashboard and API are the compose profile `dashboard`; addresses, ports,
  client id and secret are in `secrets/pluralkit.env`. The edge sends `/v2` and
  `/private` to :5000 and the rest to :8090. `DashboardBaseUrl` in
  `pluralkit-config.json` is the link the bot gives.
- Rootless dockerd has its own `/run`. The user unit `docker-secrets-link` keeps its
  `/run/secrets` pointing at the host's, else a container recreated after a deploy
  with changed secrets fails with `mkdir ...: file exists`.
- Way back: images tagged `before-2026-12-22`, and folders and dumps in
  `/srv/bots-before-2026-12-22`. Delete both when no longer needed.

**Bot code updates** (no downtime; do before the bots' data copy). The checkouts
in `~/projects` have changes VM 117 doesn't run, so re-copy and rebuild (as done for the 2026-12-04 move):
`./scripts/copy-apps.sh code && ./scripts/copy-apps.sh build fluxy pluralkit fishingbucket`.
- fluxy: `mongo` gets `GLIBC_TUNABLES=glibc.pthread.rseq=1` (compose change only).
- PluralKit: local changes in `Myriad/` (gateway/REST) and `PluralKit.Bot/`.
- FishingBucketWebsite: now built with `@sveltejs/adapter-node` (Node server, not
  Cloudflare). `config_public.json` (public, copied with the code) has `api_url: ""`,
  so the site serves the API on its own origin and proxies `/auth`, `/proxies`,
  `/tags`, `/edit`, `/api` to `BACKEND_URL` (`http://fishingbucket:5005` on the
  `fishingbucket-isolated` network). Avatars come from `fluxer.url`
  (chat.<mc-domain>). The edge only needs :3000 for the dashboard; :5005 stays
  open on the LAN for anything that calls the API directly.

**Bots** (each is offline only while its data copies):
`./scripts/copy-apps.sh data fluxy bifrost pluralkit fishingbucket sentinel arcane`
(stops each on VM 117 with restart=no, copies volumes/data), then set
`apps.live = true;` in `hosts/fluxer/default.nix` and deploy (starts all projects),
and point the edge's fluxy (:4000), bifrost (:9092) and FishingBucket (:3000;
:5005 only if the edge still routes the API separately) configs at .99. Anything else using sentinel (:8088) needs the new address.

DONE 2026-12-04: data copied, `apps.live = true` deployed, edge repointed. The
FishingBucket website image needed a fix: its Dockerfile copied only `build/`, but
adapter-node imports `zod` at runtime (500 `ERR_MODULE_NOT_FOUND`); it now has a
`prod-deps` stage (`~/projects/FishingBucketWebsite/Dockerfile`, not committed).

Rollback (bots): stop the project on .99 (`sudo systemctl --user -M apps@ stop compose-<app>`),
then `docker update --restart=unless-stopped <containers>; docker start <containers>`
on VM 117 and point the edge back at .171. Data written on .99 since cutover stays there.

## Open items
- Router: forward 7881/tcp and 7882/udp to .99 (still .171). Until then voice
  fails; LiveKit on .99 logs "could not validate external IP".
- Backups: run `bk` once on .99 (needs the B2 bucket `<fluxer-backup-bucket>`), or check
  the first 03:30 run with `journalctl -u apps-backup`.
- Until cutover, upgrade both together: VM 117 (`compose.yaml` image tag, then
  `docker compose pull && docker compose up -d` in `~/fluxer-container`) and `tag`
  here. Otherwise the step-e volume copy could go from a newer release to an older
  one. Both moved to `2026.1204.133614` on 2026-12-04.
- No rexctl rollback exists any more. Before cutover, keep VM 117's
  `~/fluxer-container` and the step-d `fluxer-final.tar.zst`. The old stack's
  stopped containers and `fluxer_*` volumes can be deleted once .99 has run fine
  for a while.
- The extra voice server `default-server-3` (VM 117 :7885/:7886) is gone since the
  migrate, so the edge's `/livekit-default-server-1` block (-> .171:7885) now
  returns 502. Check admin -> Voice Servers: remove the stale entry, and drop that
  edge block at step g if calls use the bundled server (7881/7882).
- The arcane agent connects with VM 117's token; after the move it reports VM 813's
  (rootless) Docker instead.

## authentik Agent

SSH login with an authentik account (`common/modules/authentik-agent.nix`; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
