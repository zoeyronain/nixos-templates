#!/usr/bin/env bash
# Copy what migration-backup.sh saved (from the CachyOS home) into the home of a fresh NixOS
# install. Run it on the new desktop as your user, with Waterfox, Vesktop and Steam closed.
# Needs rsync.
#
#   migration-restore.sh BACKUP [--dry-run] [--force]
#
#   BACKUP     the folder migration-backup.sh made (DEST/migration-backup-<date>), or the
#              DEST folder holding it (the newest migration-backup-* inside is used)
#   --dry-run  show what would be copied, change nothing
#   --force    also copy into a folder that already has files in it (merges, and keeps
#              the files it replaces as *.pre-restore next to them); without it such an
#              item is skipped
#
# Restores, into $HOME: .waterfox, .config/vesktop, .config/Vencord, the Proton prefixes
# (.local/share/Steam/steamapps/compatdata) and projects. Steam game files were never
# backed up: install them from Steam again.
#
# Before the first run: log in once so Steam, Waterfox and Vesktop have created their
# folders and are closed again; reinstall the games in Steam after the restore.
set -euo pipefail

items=(
  .waterfox
  .config/vesktop
  .config/Vencord
  .local/share/Steam/steamapps/compatdata
  projects
)

die() { echo "error: $*" >&2; exit 1; }

src="" dry="" force=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry=--dry-run ;;
    --force) force=1 ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option: $arg" ;;
    *) [ -z "$src" ] || die "only one BACKUP allowed"; src=$arg ;;
  esac
done
[ -n "$src" ] || die "usage: $0 BACKUP [--dry-run] [--force]"

command -v rsync >/dev/null || die "rsync is not installed"
[ -d "$src" ] || die "BACKUP does not exist: $src"
src=$(cd "$src" && pwd -P)

# Accept the DEST folder too: use the newest migration-backup-* inside it.
case "$(basename "$src")" in
  migration-backup-*) ;;
  *)
    newest=$(find "$src" -maxdepth 1 -type d -name 'migration-backup-*' | sort | tail -n 1)
    [ -n "$newest" ] || die "no migration-backup-* folder in $src"
    src=$newest
    ;;
esac
echo "restoring from $src"

home=$(cd "$HOME" && pwd -P)
[ "$(id -u)" != 0 ] || die "run as your own user, not root"

# Live profiles must not change under the copy.
for app in waterfox vesktop steam; do
  if pgrep -u "$USER" -x "$app" >/dev/null 2>&1 || pgrep -u "$USER" -f "/$app" >/dev/null 2>&1; then
    die "$app is running; close it first"
  fi
done

# Which items are in the backup, and are they safe to copy into?
todo=()
for i in "${items[@]}"; do
  if [ ! -d "$src/$i" ]; then
    echo "skip (not in the backup): $i"
    continue
  fi
  if [ -L "$home/$i" ]; then
    echo "skip (a symlink here, not touching it): $i -> $(readlink "$home/$i")"
    continue
  fi
  if [ "$force" = 0 ] && [ -d "$home/$i" ] && [ -n "$(find "$home/$i" -mindepth 1 -print -quit 2>/dev/null)" ]; then
    echo "skip (already has files; use --force to merge): $i"
    continue
  fi
  todo+=("$i")
done
[ "${#todo[@]}" -gt 0 ] || die "nothing to restore"

need=$(cd "$src" && du -sk --apparent-size "${todo[@]}" 2>/dev/null | awk '{s+=$1} END {print s+0}')
free=$(df -Pk "$home" | awk 'NR==2 {print $4}')
echo "needs up to $((need / 1024 / 1024)) GiB, free in $home: $((free / 1024 / 1024)) GiB"
[ "$need" -lt "$free" ] || die "not enough free space in $home"

rsync_args=(-aHAX --info=progress2 --human-readable)
[ "$force" = 0 ] || rsync_args+=(--backup --suffix=.pre-restore)
verify_args=(-aHAX --dry-run --itemize-changes)

for i in "${todo[@]}"; do
  echo
  echo "==> $i"
  [ -n "$dry" ] || mkdir -p "$home/$i"
  rsync "${rsync_args[@]}" $dry "$src/$i/" "$home/$i/"
done

[ -z "$dry" ] || { echo; echo "dry run only, nothing was copied"; exit 0; }

# Verify: a second dry-run pass must have nothing left to copy.
echo
echo "==> verifying"
bad=0
for i in "${todo[@]}"; do
  # Directory timestamp-only lines ('.d..t......') are noise, not missing data.
  left=$(rsync "${verify_args[@]}" "$src/$i/" "$home/$i/" | grep -v '^\.d' | grep -c '^[<>ch.][fdLDS]' || true)
  printf '%-45s %s differences, %s\n' "$i" "$left" "$(du -sh "$home/$i" | cut -f1)"
  [ "$left" = 0 ] || bad=1
done
[ "$bad" = 0 ] || die "verify found differences; run the same command again"
echo
echo "done. Start Steam and reinstall the games; Proton picks up the restored prefixes."
