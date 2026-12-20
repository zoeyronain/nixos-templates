#!/usr/bin/env bash
# Build every server host's system once per commit on main, put it in the LAN cache (the
# `cache` CT, harmonia), then move the `built` branch to that commit. comin on the
# hosts follows `built`, so they only see commits whose systems are already in the
# cache and download instead of building (see cache/nixos/README.md).
#
#   scripts/cache-build.sh            one pass; does nothing if built == main
#   FORCE=1 scripts/cache-build.sh    rebuild main even if it is built or failed before
#
# Runs on the builder CT (builder/nixos/modules/builder.nix defines the units); the steps
# below are for running it on another machine instead (never on both).
# Run by the systemd user timer scripts/cache-build.timer (every 2 min), from its own
# clone, ~/.cache/nixos-cache-build/repo (never your checkout), which each run moves
# to the commit it builds, so the script and units update themselves. Install once:
#   git clone https://github.com/zoeyronain/nixos-templates ~/.cache/nixos-cache-build/repo
#   ln -s ~/.cache/nixos-cache-build/repo/scripts/cache-build.{service,timer} ~/.config/systemd/user/
#   systemctl --user daemon-reload && systemctl --user enable --now cache-build.timer
# Watch: journalctl --user -u cache-build -f
# After moving `built` it starts scripts/sbom-upload.sh (Dependency-Track SBOMs) as its
# own unit, sbom-upload-<sha>; that one never affects this run.
# All-or-nothing: if any host fails to build or the copy fails, `built` stays where it
# was and the commit is marked failed (skipped until main moves on, or FORCE=1).
#
# Needs: gh logged in (fetching the private `site` input, pushing `built`), the deploy
# key (~/.ssh/nixos-deploy) for the cache CT, ~/projects/nixos-site/site-vars.sh.
set -euo pipefail

# Everything in main(): the run checks out a new revision of this very file.
main() {
self=$(cd "$(dirname "$0")" && pwd)
work=$HOME/.cache/nixos-cache-build
repo_url=https://github.com/zoeyronain/nixos-templates.git
mkdir -p "$work/out" "$work/failed"
exec 9>"$work/lock"
flock -n 9 || { echo "another run is in progress"; exit 0; }

source "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
source "$self/lib-ssh.sh"
cache=zastra@$IP_CACHE

token=$(gh auth token)
NIX_CONFIG="access-tokens = github.com=$token
experimental-features = nix-command flakes${NIX_CONFIG:+
$NIX_CONFIG}"
export NIX_CONFIG
git_() { git -C "$work/repo" -c credential.helper= -c credential.helper='!gh auth git-credential' "$@"; }

[ -d "$work/repo/.git" ] || git -c credential.helper='!gh auth git-credential' clone -q "$repo_url" "$work/repo"
git_ fetch -q --prune origin
main=$(git_ rev-parse origin/main)
built=$(git_ rev-parse -q --verify origin/built || true)

if [ "$main" = "$built" ] && [ -z "${FORCE:-}" ]; then exit 0; fi
if [ -e "$work/failed/$main" ] && [ -z "${FORCE:-}" ]; then exit 0; fi

git_ checkout -q --detach "$main"
cd "$work/repo"
echo "building ${main:0:12} (built: ${built:0:12})"

hosts=() paths=() failed=()
for d in */nixos; do
  [ -f "$d/flake.nix" ] || continue
  [ -e "$d/.retired" ] && continue # no longer a host (see README)
  n=${d%/nixos}
  [ "$n" = desktop ] && continue # not on comin: it builds for itself
  if nix build --out-link "$work/out/$n" \
      "./$d#nixosConfigurations.$n.config.system.build.toplevel" 2>"$work/out/$n.log"; then
    hosts+=("$n") paths+=("$(readlink -f "$work/out/$n")")
  else
    failed+=("$n")
    echo "  $n: FAILED (log: $work/out/$n.log)"
    tail -5 "$work/out/$n.log" | sed 's/^/    /'
  fi
done
if [ ${#failed[@]} -gt 0 ]; then
  touch "$work/failed/$main"
  echo "not moving built: ${failed[*]} failed"
  exit 1
fi

echo "copying ${#paths[@]} systems to $IP_CACHE"
if ! nix copy --no-check-sigs --to "ssh-ng://$cache" "${paths[@]}"; then
  echo "copy failed; not moving built (retried next run)"
  exit 1
fi

# Pin each system on the cache as a profile, so its GC keeps them (14 days of
# generations, nix.gc there).
# VM hosts (amp, fluxer) also get their kernel and modules pinned as profiles of
# their own, <host>-kernel and <host>-kernel-modules: a custom kernel (amp's CachyOS LTO
# build) takes long to rebuild, so this keeps it even if its system is removed from the
# cache. The paths come from the built system's own `kernel` / `kernel-modules` links, so
# nothing is evaluated twice. Containers have no kernel and are skipped.
pins="sudo mkdir -p /nix/var/nix/profiles/cache"
for i in "${!hosts[@]}"; do
  h=${hosts[$i]} p=${paths[$i]}
  pins+=" && sudo nix-env -p /nix/var/nix/profiles/cache/$h --set $p >/dev/null"
  if [ -e "$p/kernel" ]; then
    kernel=$(readlink -f "$p/kernel" | grep -oE '^/nix/store/[^/]+')
    modules=$(readlink -f "$p/kernel-modules")
    pins+=" && sudo nix-env -p /nix/var/nix/profiles/cache/$h-kernel --set $kernel >/dev/null"
    pins+=" && sudo nix-env -p /nix/var/nix/profiles/cache/$h-kernel-modules --set $modules >/dev/null"
    echo "  $h: pinning kernel $(basename "$kernel")"
  fi
done
ssh -o BatchMode=yes "$cache" "$pins"

git_ push -q origin "$main:refs/heads/built"
rm -f "$work/failed/$main"
echo "built -> ${main:0:12} (${#hosts[@]} hosts)"

# SBOMs for Dependency-Track (scripts/sbom-upload.sh), as a unit of its own: this run
# holds the lock, and an upload must never delay the next build or `built`.
if systemd-run --user --quiet --collect --unit="sbom-upload-${main:0:12}" \
    --setenv=PATH="$PATH" ${NIX_CONFIG:+--setenv=NIX_CONFIG} ${GH_TOKEN:+--setenv=GH_TOKEN} "$work/repo/scripts/sbom-upload.sh" "${hosts[@]}"; then
  echo "sbom upload started: journalctl --user -u sbom-upload-${main:0:12}"
else
  echo "sbom upload not started"
fi
}
main "$@"
