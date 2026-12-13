#!/usr/bin/env bash
# Back up the important folders of the CachyOS home before that disk goes. Run it ON
# CachyOS, as your user, with Waterfox, Vesktop and Steam closed. Needs rsync.
#
#   migration-backup.sh DEST [--dry-run] [--no-excludes]
#
#   DEST            an existing folder on ANOTHER disk (a mounted HDD or the NAS); the copy
#                   goes to DEST/migration-backup-<date>/<item>/
#   --dry-run       show what would be copied, change nothing
#   --no-excludes   also copy caches and build folders (node_modules, target, ...)
#
# What is copied (relative to $HOME): .waterfox, .config/vesktop, .config/Vencord,
# the Proton prefixes (.local/share/Steam/steamapps/compatdata) and projects.
# Steam game files are NOT copied.
#
# Re-running the same command resumes or refreshes the copy. To restore an item, run the
# reverse rsync, e.g.:  rsync -aHAX DEST/migration-backup-<date>/projects/ ~/projects/
set -euo pipefail

items=(
  .waterfox
  .config/vesktop
  .config/Vencord
  .local/share/Steam/steamapps/compatdata
  projects
)
excludes=(
  cache2 GPUCache 'Code Cache' node_modules target .direnv result
)

die() { echo "error: $*" >&2; exit 1; }

dest="" dry="" use_excludes=1
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry=--dry-run ;;
    --no-excludes) use_excludes=0 ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option: $arg" ;;
    *) [ -z "$dest" ] || die "only one DEST allowed"; dest=$arg ;;
  esac
done
[ -n "$dest" ] || die "usage: $0 DEST [--dry-run] [--no-excludes]"

command -v rsync >/dev/null || die "rsync is not installed"
[ -d "$dest" ] || die "DEST does not exist: $dest"
dest=$(cd "$dest" && pwd -P)
home=$(cd "$HOME" && pwd -P)

# DEST must be on another disk than the home, or the backup dies with the disk.
[ "$(stat -c %d "$dest")" != "$(stat -c %d "$home")" ] ||
  die "DEST is on the same disk as $home; use a mounted HDD or the NAS"

# Live profiles copy inconsistent, so refuse while the apps run.
for app in waterfox vesktop steam; do
  if pgrep -u "$USER" -x "$app" >/dev/null 2>&1 || pgrep -u "$USER" -f "/$app" >/dev/null 2>&1; then
    die "$app is running; close it first"
  fi
done

# Only the items that exist.
present=()
for i in "${items[@]}"; do
  if [ -e "$home/$i" ]; then present+=("$i"); else echo "skip (not found): $i"; fi
done
[ "${#present[@]}" -gt 0 ] || die "nothing to back up under $home"

rsync_args=(-aHAX --info=progress2 --human-readable)
if [ "$use_excludes" = 1 ]; then
  for e in "${excludes[@]}"; do rsync_args+=(--exclude "$e"); done
fi

verify_args=(-aHAX --dry-run --itemize-changes "${rsync_args[@]:3}")

# Space check (sizes include the excluded caches, so this is a safe upper bound).
need=$(cd "$home" && du -sk --apparent-size "${present[@]}" 2>/dev/null | awk '{s+=$1} END {print s+0}')
free=$(df -Pk "$dest" | awk 'NR==2 {print $4}')
echo "needs up to $((need / 1024 / 1024)) GiB, free on DEST: $((free / 1024 / 1024)) GiB"
[ "$need" -lt "$free" ] || die "not enough free space on DEST"

target="$dest/migration-backup-$(date +%F)"
[ -n "$dry" ] || mkdir -p "$target"

for i in "${present[@]}"; do
  echo
  echo "==> $i"
  [ -n "$dry" ] || mkdir -p "$target/$i"
  rsync "${rsync_args[@]}" $dry "$home/$i/" "$target/$i/"
done

[ -z "$dry" ] || { echo; echo "dry run only, nothing was copied"; exit 0; }

# Verify: a second dry-run pass must have nothing left to copy.
echo
echo "==> verifying"
bad=0
for i in "${present[@]}"; do
  # Directory timestamp-only lines ('.d..t......') are noise, not missing data.
  left=$(rsync "${verify_args[@]}" "$home/$i/" "$target/$i/" | grep -v '^\.d' | grep -c '^[<>ch.][fdLDS]' || true)
  printf '%-45s %s differences, %s\n' "$i" "$left" "$(du -sh "$target/$i" | cut -f1)"
  [ "$left" = 0 ] || bad=1
done
[ "$bad" = 0 ] || die "verify found differences; run the same command again"
echo
echo "done: $target"
