#!/usr/bin/env bash
# Give the repositories on the home Forgejo what their workflows need. For each one: a
# new SSH key that may push to its GitHub copy (deploy key there, Actions secret
# MIRROR_KEY here), the label `automerge` and the setting it needs; for nixos-templates
# also LEAK_DENYLIST.
# Running it again replaces the keys.
#
#   forgejo/nixos/scripts/actions-setup.sh
#
# Asks for a Forgejo access token (hidden, not stored): Settings > Applications, with
# "repository" and "issue" (for the label), both Read and write. It can be deleted there
# afterwards.
# Needs `gh` logged in. Nothing secret is printed.
set -euo pipefail

# Forgejo name = GitHub name
repos=(nixos-templates=nixos-templates nixos-site=nixos-site gitbooks=GitBooks)
github=zoeyronain
title="Forgejo sync"

site=${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}
# shellcheck source=/dev/null
. "$site"
api=https://git.${DOMAIN_LAB:?not in site-vars.sh}/api/v1

tmp=$(mktemp -d)
chmod 700 "$tmp"
trap 'find "$tmp" -type f -exec shred -u {} + 2>/dev/null; rm -rf "$tmp"' EXIT

gh auth status >/dev/null
read -rsp "Forgejo access token (hidden): " token
echo
printf 'Authorization: token %s\n' "$token" >"$tmp/auth"
call() { # <method> <path>, body on stdin
  curl -sS --fail -o "$tmp/out" -X "$1" -H @"$tmp/auth" -H 'Content-Type: application/json' --data-binary @- "$api/$2"
}
secret() { # <owner/repo> <name> <file>
  jq -Rs '{data: .}' <"$3" | call PUT "repos/$1/actions/secrets/$2"
}

for pair in "${repos[@]}"; do
  gh_repo=$github/${pair#*=}
  curl -sS --fail -H @"$tmp/auth" "$api/repos/search?q=${pair%%=*}&limit=50" >"$tmp/found"
  repo=$(jq -r --arg n "${pair%%=*}" '[.data[] | select(.name == $n)][0].full_name // empty' "$tmp/found")
  [ -n "$repo" ] || { echo "no repository ${pair%%=*} on Forgejo" >&2; exit 1; }

  rm -f "$tmp/key" "$tmp/key.pub"
  ssh-keygen -q -t ed25519 -N '' -C "$title" -f "$tmp/key"
  old=$(gh repo deploy-key list -R "$gh_repo" --json id,title --jq ".[] | select(.title == \"$title\") | .id")
  gh repo deploy-key add "$tmp/key.pub" -R "$gh_repo" --title "$title" --allow-write >/dev/null
  secret "$repo" MIRROR_KEY "$tmp/key"
  for id in $old; do gh repo deploy-key delete "$id" -R "$gh_repo" >/dev/null; done

  if [ "$pair" = nixos-templates=nixos-templates ]; then
    secret "$repo" LEAK_DENYLIST "$(dirname "$site")/denylist.txt"
  fi

  curl -sS --fail -H @"$tmp/auth" "$api/repos/$repo/labels?limit=50" >"$tmp/labels"
  if ! jq -e 'any(.[]; .name == "automerge")' "$tmp/labels" >/dev/null; then
    echo '{"name":"automerge","color":"#0e8a16","description":"Merge automatically once the checks pass"}' |
      call POST "repos/$repo/labels"
  fi
  # The automerge job pushes the merge itself and then marks the pull request as merged.
  echo '{"allow_manual_merge":true}' | call PATCH "repos/$repo"
  echo "$repo: ready"
done
