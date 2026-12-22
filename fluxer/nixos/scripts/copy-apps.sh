#!/usr/bin/env bash
# Copy the bots to VM 813 without stopping anything on VM 117.
#
#   ./scripts/copy-apps.sh code     # repos/compose files: LOCAL_DIRS from ~/projects/<dir>
#                                   # on this machine (SRC=... to change), the rest from
#                                   # VM 117. No secrets, no data.
#   ./scripts/copy-apps.sh images   # the exact images VM 117's containers run
#   ./scripts/copy-apps.sh build [app...]  # rebuild the images on VM 813 from the
#                                   # copied code (default: fluxy pluralkit fishingbucket)
#   ./scripts/copy-apps.sh data <app...>  # CUTOVER ONLY: stops the app on VM 117,
#                                   # copies its volumes/data, leaves VM 813 side stopped
#
# Secrets (.env, config.json) are never copied here: they come from sops
# (scripts/import-secrets.sh) and are linked in by modules/bots.nix.
set -euo pipefail
# LAN addresses and domains: the private site repo (see the top-level README).
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
LAN_PREFIX="${LAN_CIDR%.*}"
OLD=zastra@${IP_FLUXER_OLD}
NEW=zastra@${IP_FLUXER}
new() { ssh "$NEW" "$@"; }
old() { ssh "$OLD" "$@"; }
# Run docker as apps on the new VM (rootless).
ND='sudo -u apps env XDG_RUNTIME_DIR=/run/user/2000 DOCKER_HOST=unix:///run/user/2000/docker.sock docker'

# Local checkouts with the bot updates; dir here = dir on VM 117 (under ~zastra)
# = dir on VM 813 (under /srv/apps).
SRC=${SRC:-$HOME/projects}
# Taken from $SRC; every other dir in DIRS comes from VM 117.
LOCAL_DIRS=" fluxy bifrost PluralKit FishingBucket FishingBucketWebsite "
# These run the forks' `remove-discord` branches: taken from $SRC/<dir>-no-discord. The
# plain checkouts still have the Discord code, never copy those to the VM.
NO_DISCORD=" PluralKit FishingBucket FishingBucketWebsite "
DIRS="fluxy bifrost PluralKit FishingBucket FishingBucketWebsite sentinel"
EXCLUDES=(
  --exclude='./.env' --exclude='./.env.*' --exclude='./config.json'
  --exclude='./config_public.json' --exclude='./.git'
  --exclude='./config-old.json' --exclude='./config/config.json'
  --exclude='./data' --exclude='./runtime' --exclude='./logs'
  --exclude='./database' --exclude='./database*.sqlite*' --exclude='./database-*'
  --exclude='./api_database.sqlite*' --exclude='node_modules' --exclude='./.venv'
  --exclude='./.devenv' --exclude='./.svelte-kit' --exclude='*.swp'
)

code() {
  for d in $DIRS; do
    if [[ "$LOCAL_DIRS" == *" $d "* ]]; then
      local from="$SRC/$d"
      [[ "$NO_DISCORD" != *" $d "* ]] || from+=-no-discord
      echo "== code $d (from $from)"
      tar -C "$from" "${EXCLUDES[@]}" -cf - . | new "sudo -u apps tar -C /srv/apps/$d -xf - --no-same-owner"
    else
      echo "== code $d (from VM 117)"
      old "tar -C ~/$d ${EXCLUDES[*]} -cf - ." | new "sudo -u apps tar -C /srv/apps/$d -xf - --no-same-owner"
    fi
  done
  new "sudo sh -c 'du -sh /srv/apps/*' | sort -k2"
}

# Rebuild the compose-built images on VM 813 from the code copied by `code`
# (bifrost, sentinel and arcane use published images: nothing to build).
build() {
  local apps=("$@")
  [ ${#apps[@]} -gt 0 ] || apps=(fluxy pluralkit fishingbucket)
  for app in "${apps[@]}"; do
    echo "== build $app"
    new "appc $app build"
  done
}

# container on VM 117 -> image name used on VM 813 (compose files reference these)
declare -A IMAGES=(
  [fluxy-fluxy-bot-1]=fluxy-fluxy-bot:latest
  [fluxy-fluxy-web-1]=fluxy-fluxy-web:latest
  [fluxy-mongo-1]=mongo:8
  [pluralkit-bot-1]=pluralkit-bot:latest
  [pluralkit-migrate-1]=pluralkit-migrate:latest
  [pluralkit-db-1]=postgres:17-alpine
  [pluralkit-redis-1]=redis:alpine
  [bifrost]=kartoffelchipss/bifrost:latest
  [bifrost_postgres]=postgres:16
  [fishingbucket-old]=fishingbucket:latest
  [fishingbucket-website-old]=fishingbucket-website:latest
  [altcha_sentinel]=ghcr.io/altcha-org/sentinel:1.41.1
  [arcane-edge-agent]=ghcr.io/getarcaneapp/agent:latest
)

images() {
  for c in "${!IMAGES[@]}"; do
    local tag=${IMAGES[$c]} id
    id=$(old "docker inspect -f '{{.Image}}' $c")
    echo "== $c -> $tag (${id:7:12})"
    if new "$ND image inspect -f '{{.Id}} {{index .Config.Labels \"migrate.source\"}}' $tag 2>/dev/null" | grep -q "$id"; then
      echo "   already there"; continue
    fi
    if old "docker image inspect $id >/dev/null 2>&1"; then
      old "docker save $id | zstd -q -T0" | new "zstd -dq | $ND load -q >/dev/null && $ND tag $id $tag"
    else
      # The tag was rebuilt and the running image is gone from VM 117's store:
      # snapshot the running container (no pause), copy it, drop the temp tag.
      echo "   image gone on VM 117; using docker commit --pause=false $c"
      old "docker commit --pause=false $c migrate/$c:snapshot >/dev/null"
      old "docker save migrate/$c:snapshot | zstd -q -T0" \
        | new "zstd -dq | $ND load -q >/dev/null && $ND tag migrate/$c:snapshot $tag && $ND rmi migrate/$c:snapshot >/dev/null"
      old "docker rmi migrate/$c:snapshot >/dev/null"
    fi
  done
  new "$ND pull -q alpine:3 >/dev/null; $ND pull -q ghcr.io/fluxerapp/fluxer:2026.1204.133614 >/dev/null; $ND image ls"
}

# CUTOVER: per app, stop its containers on VM 117 (and set restart=no so a reboot
# does not bring them back), copy its volumes / data dirs into VM 813 with
# numeric owners kept (rootless: container uids map to 200000+), leave the
# new side stopped. Start it with `systemctl --user -M apps@ start compose-<app>`
# or by setting apps.live = true.
#   ./scripts/copy-apps.sh data fluxy bifrost pluralkit fishingbucket sentinel arcane
declare -A CONTAINERS=(
  [fluxy]="fluxy-fluxy-web-1 fluxy-fluxy-bot-1 fluxy-mongo-1"
  [bifrost]="bifrost bifrost_postgres"
  [pluralkit]="pluralkit-bot-1 pluralkit-db-1 pluralkit-redis-1"
  [fishingbucket]="fishingbucket-website-old fishingbucket-old"
  [sentinel]="altcha_sentinel"
  [arcane]="arcane-edge-agent"
)
declare -A VOLUMES=(
  [fluxy]="fluxy_mongo_data fluxy_gateway_session"
  [bifrost]="bifrost_postgres_data"
  [pluralkit]="pluralkit_db_data"
  [fishingbucket]=""
  [sentinel]="sentinel_altcha_sentinel_data"
  [arcane]="arcane_arcane-data"
)

data() {
  [ $# -gt 0 ] || { echo "usage: $0 data <app...> (${!CONTAINERS[*]})" >&2; exit 2; }
  for app in "$@"; do
    [ -n "${CONTAINERS[$app]+x}" ] || { echo "unknown app $app" >&2; exit 2; }
    echo "== $app: stop on VM 117 (${CONTAINERS[$app]})"
    old "docker update --restart=no ${CONTAINERS[$app]} >/dev/null && docker stop -t 60 ${CONTAINERS[$app]} >/dev/null"
    new "sudo systemctl --user -M apps@ stop compose-$app 2>/dev/null || true"
    # Create the project's containers/volumes (not started) so compose owns them.
    new "appc $app create >/dev/null 2>&1 || appc $app create"
    new "appc $app stop >/dev/null 2>&1 || true"
    for v in ${VOLUMES[$app]}; do
      echo "   volume $v"
      new "$ND volume inspect $v >/dev/null"
      old "docker run --rm -v $v:/v:ro alpine:3 tar -C /v --numeric-owner -cf - ." \
        | new "$ND run --rm -i -v $v:/v alpine:3 sh -c 'find /v -mindepth 1 -delete && tar -C /v --numeric-owner -xpf -'"
      echo "   $(old "docker run --rm -v $v:/v:ro alpine:3 du -s /v | cut -f1") KiB -> $(new "$ND run --rm -v $v:/v:ro alpine:3 du -s /v | cut -f1") KiB"
    done
    if [ "$app" = fishingbucket ]; then
      echo "   data/ runtime/"
      old "sudo tar -C ~/FishingBucket --numeric-owner -cf - data runtime" \
        | new "$ND run --rm -i -v /srv/apps/FishingBucket:/fb alpine:3 sh -c 'rm -rf /fb/data /fb/runtime && tar -C /fb --numeric-owner -xpf -'"
    fi
  done
  echo "Copied. VM 117 containers are stopped with restart=no (undo: docker update --restart=unless-stopped ...; docker start ...)."
}

cmd="${1:?usage: $0 code|images|build [app...]|data <app...>}"; shift; "$cmd" "$@"
