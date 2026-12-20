#!/usr/bin/env bash
# Weekly flake-input update as one pull request (branch `flake-update`) for review.
#
#   scripts/flake-update.sh                one pass: update, build, open/refresh the PR
#   DRY_RUN=1 scripts/flake-update.sh      same, but no commit, push or PR
#   HOSTS="unifi dtrack" …                 only these hosts (testing; the timer does all)
#   UPDATE_INPUTS=none …                   update nothing (testing the no-change path)
#
# For every */nixos flake (except desktop, see README) it updates all inputs except `site` (that one moves with
# scripts/bump-site.sh), builds each host's new system, and compares it with the one
# running now: cache-build's out-link ~/.cache/nixos-cache-build/out/<host> (the system
# `built` deploys), or, if missing, a build of origin/main. The PR body lists failed
# builds first, then each changed package once (old → new, which hosts), each host's
# closure size change, and the full `nvd diff` per host (collapsed).
# - no input changed → "no input changes", nothing else happens
# - an open PR from `flake-update` is updated in place (force-push + new body); a new
#   one is opened otherwise; it is a draft while any host fails to build
# - never labelled automerge: you review and merge it; cache-build then builds main
#   as usual and `built` moves
#
# Runs on the builder CT (builder/nixos/modules/builder.nix defines the units); the steps
# below are for running it on another machine instead (never on both).
# Run by the systemd user timer scripts/flake-update.timer (Sunday 04:00, catches up
# after downtime), from its own clone ~/.cache/nixos-flake-update/repo, reset to
# origin/main on each run. Install once:
#   git clone https://github.com/zoeyronain/nixos-templates ~/.cache/nixos-flake-update/repo
#   ln -s ~/.cache/nixos-flake-update/repo/scripts/flake-update.{service,timer} ~/.config/systemd/user/
#   systemctl --user daemon-reload && systemctl --user enable --now flake-update.timer
# Watch: journalctl --user -u flake-update -f      Run now: systemctl --user start flake-update
#
# Needs: gh logged in (private `site` input, push, PR).
set -euo pipefail

main() {
work=${WORK:-$HOME/.cache/nixos-flake-update}
repo_url=https://github.com/zoeyronain/nixos-templates.git
cache_out=${CACHE_OUT:-$HOME/.cache/nixos-cache-build/out}
branch=flake-update
dry=${DRY_RUN:-0}
mkdir -p "$work"
exec 9>"$work/lock"
flock -n 9 || { echo "another run is in progress"; exit 0; }

token=$(gh auth token)
NIX_CONFIG="access-tokens = github.com=$token
experimental-features = nix-command flakes${NIX_CONFIG:+
$NIX_CONFIG}"
export NIX_CONFIG
git_() { git -C "$work/repo" -c credential.helper= -c credential.helper='!gh auth git-credential' "$@"; }

[ -d "$work/repo/.git" ] || git -c credential.helper='!gh auth git-credential' clone -q "$repo_url" "$work/repo"
git_ fetch -q --prune origin
git_ checkout -q -B "$branch" origin/main
git_ reset -q --hard origin/main
git_ clean -q -fdx -e result
cd "$work/repo"
base=$(git rev-parse HEAD)

flakes=()
for d in */nixos; do
  [ -f "$d/flake.lock" ] || continue
  [ -e "$d/.retired" ] && continue # no longer a host (see README)
  n=${d%/nixos}
  [ "$n" = desktop ] && continue # not built here (it starves pve); updated by hand, see README
  if [ -n "${HOSTS:-}" ] && ! grep -qw -- "$n" <<<"$HOSTS"; then continue; fi
  flakes+=("$n")
done
[ ${#flakes[@]} -gt 0 ] || { echo "no hosts selected"; exit 1; }

# 1. Update inputs (all but site).
for n in "${flakes[@]}"; do
  [ "${UPDATE_INPUTS:-}" = none ] && continue
  mapfile -t inputs < <(jq -r '.nodes.root.inputs | keys[] | select(. != "site")' "$n/nixos/flake.lock")
  [ ${#inputs[@]} -gt 0 ] || continue
  nix flake update --flake "./$n/nixos" "${inputs[@]}" 2>"$work/update-$n.log" ||
    { echo "$n: flake update FAILED"; tail -5 "$work/update-$n.log"; exit 1; }
done
if git diff --quiet; then
  echo "no input changes"
  exit 0
fi
changed=()
for n in "${flakes[@]}"; do
  git diff --quiet -- "$n/nixos/flake.lock" || changed+=("$n")
done
echo "inputs changed for: ${changed[*]}"

# 2. Build new and old systems, diff them.
nvd=$(nix build --no-link --print-out-paths ./cache/nixos#nixosConfigurations.cache.pkgs.nvd)/bin/nvd
rm -rf "$work/new" "$work/old" "$work/diff"
mkdir -p "$work/new" "$work/old" "$work/diff"
failed=() built=()
for n in "${changed[@]}"; do
  if ! nix build --out-link "$work/new/$n" \
      "./$n/nixos#nixosConfigurations.$n.config.system.build.toplevel" 2>"$work/new/$n.log"; then
    failed+=("$n")
    echo "$n: build FAILED (log: $work/new/$n.log)"
    continue
  fi
  old=$cache_out/$n
  if [ ! -e "$old" ]; then
    echo "$n: no cache-build system, building the old system from origin/main"
    [ -d "$work/main" ] || git worktree add -q --detach "$work/main" origin/main
    git -C "$work/main" checkout -q --detach "$base"
    old=$work/old/$n
    nix build --out-link "$old" "$work/main/$n/nixos#nixosConfigurations.$n.config.system.build.toplevel" \
      2>"$work/old/$n.log" || { echo "$n: old system build failed, no diff"; old=; }
  fi
  echo "$n: built (old: ${old:-none})"
  built+=("$n")
  if [ -n "$old" ]; then
    "$nvd" --color never diff "$old" "$work/new/$n" >"$work/diff/$n" 2>&1 || true
  fi
done

# 3. PR body.
body=$work/pr-body.md
{
  echo "Weekly update of every host flake's inputs except \`site\` ($(date +%F))."
  echo
  if [ ${#failed[@]} -gt 0 ]; then
    echo "## ⚠️ Failed to build"
    for n in "${failed[@]}"; do
      # No log excerpt: this body is public and eval errors can quote private site values.
      echo "- **$n** (log on the admin machine: \`~/.cache/nixos-flake-update/new/$n.log\`)"
    done
    echo
  fi
  # Version changes of all hosts: package \t old → new \t host. Each host's own
  # nixos-system-<host> entry only carries the NixOS version label: one line for those.
  changes=$(for n in "${built[@]}"; do
    [ -f "$work/diff/$n" ] || continue
    sed -n '/^Version changes:/,/^[A-Z][a-z]* packages:\|^Closure size:/p' "$work/diff/$n" |
      sed -nE 's/^\[[UDC][.*]\][[:space:]]+#[0-9]+[[:space:]]+([^[:space:]]+)[[:space:]]+(.+) -> (.+)$/\1\t\2\t\3/p' |
      awk -F'\t' -v h="$n" '$2 != $3 { print $1 "\t" $2 " → " $3 "\t" h }'
  done)
  versions=$(grep -P '^nixos-system-[^\t]+\t' <<<"$changes" | cut -f2 | sort -u | paste -sd ';' | sed 's/;/; /g' || true)
  [ -n "$versions" ] && echo "NixOS version: $versions" && echo
  echo "## Package changes"
  echo
  echo "| Package | Old → new | Hosts |"
  echo "|---|---|---|"
  { grep -v -P '^nixos-system-[^\t]+\t' <<<"$changes" | grep . || true; } | sort | awk -F'\t' '
    { k = $1 "\t" $2; hosts[k] = (k in hosts) ? hosts[k] ", " $3 : $3; if (!(k in seen)) { seen[k] = 1; order[++i] = k } }
    END { for (j = 1; j <= i; j++) { split(order[j], a, "\t"); print "| " a[1] " | " a[2] " | " hosts[order[j]] " |" } }'
  echo
  echo "## Closure size"
  echo
  echo "| Host | Change |"
  echo "|---|---|"
  for n in "${built[@]}"; do
    if [ -f "$work/diff/$n" ]; then
      echo "| $n | $(grep -m1 '^Closure size:' "$work/diff/$n" | sed 's/^Closure size: //') |"
    else
      echo "| $n | (no old system to compare) |"
    fi
  done
  echo
  echo "## Per host"
  for n in "${built[@]}"; do
    [ -f "$work/diff/$n" ] || continue
    echo
    echo "<details><summary>$n</summary>"
    echo
    echo '```'
    head -c 20000 "$work/diff/$n"
    echo '```'
    echo "</details>"
  done
} >"$body"
# GitHub caps a PR body at 65536 characters.
if [ "$(wc -c <"$body")" -gt 60000 ]; then
  head -c 60000 "$body" >"$body.tmp" && mv "$body.tmp" "$body"
  printf '\n\n…(cut; full diffs: %s/diff on the admin machine)\n' "$work" >>"$body"
fi
echo "PR body: $body"

if [ "$dry" = 1 ]; then
  echo "dry run: no commit, push or PR"
  exit 0
fi

# 4. Commit, push, open or update the PR.
git add -- */nixos/flake.lock
git_ commit -q -m "flake.lock: weekly input update ($(date +%F))"
git_ push -q -f origin "HEAD:refs/heads/$branch"
title="flake.lock: weekly input update ($(date +%F))"
pr=$(gh pr list --repo zoeyronain/nixos-templates --head "$branch" --state open --json number --jq '.[0].number // empty')
if [ -n "$pr" ]; then
  gh pr edit "$pr" --repo zoeyronain/nixos-templates --title "$title" --body-file "$body" >/dev/null
else
  args=()
  [ ${#failed[@]} -gt 0 ] && args+=(--draft)
  gh pr create --repo zoeyronain/nixos-templates --base main --head "$branch" \
    --title "$title" --body-file "$body" "${args[@]}" >/dev/null
  pr=$(gh pr list --repo zoeyronain/nixos-templates --head "$branch" --state open --json number --jq '.[0].number')
fi
draft=$(gh pr view "$pr" --repo zoeyronain/nixos-templates --json isDraft --jq .isDraft)
if [ ${#failed[@]} -gt 0 ] && [ "$draft" = false ]; then
  gh pr ready "$pr" --repo zoeyronain/nixos-templates --undo >/dev/null
elif [ ${#failed[@]} -eq 0 ] && [ "$draft" = true ]; then
  gh pr ready "$pr" --repo zoeyronain/nixos-templates >/dev/null
fi
echo "PR #$pr updated (${#built[@]} built, ${#failed[@]} failed)"
}
main "$@"
