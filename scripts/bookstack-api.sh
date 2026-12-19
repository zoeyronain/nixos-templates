#!/usr/bin/env bash
# Call the BookStack API with an API token, on the bookstack host.
#
#   scripts/bookstack-api.sh GET /api/books
#   scripts/bookstack-api.sh POST /api/books <book.json      # JSON body on stdin
#   scripts/bookstack-api.sh PUT /api/pages/12 <page.json
#
# Nothing is decrypted on this machine. The token is a sops secret
# (bookstack/nixos/secrets/bookstack-api-token, content `<token id>:<token secret>`)
# that sops-nix decrypts on the host to /var/lib/secrets/bookstack-api-token (root
# only). This script runs curl there over ssh as root, against localhost, and hands
# the token to curl through a file descriptor, so it is never printed and never in a
# command line.
#
# Create the token once: in BookStack give your role "Access system API", then your
# profile > Access & Security > API Tokens > Create Token. Then from the repo root, in
# zsh (it asks for both values, hidden):
#   (cd bookstack/nixos && read -rs "i?token id: " && echo && read -rs "s?token secret: " && echo && printf %s "$i:$s" | sops encrypt --input-type binary --output-type binary --filename-override secrets/bookstack-api-token /dev/stdin >secrets/bookstack-api-token)
# Commit and merge it; comin then installs it on the host.
#
# Settings (environment):
#   BOOKSTACK_HOST   ssh name of the host (default bookstack, see ssh-config.sh)
set -euo pipefail

host=${BOOKSTACK_HOST:-bookstack-emrg}

case ${1:-} in
  GET | DELETE) body=0 ;;
  POST | PUT) body=1 ;;
  *)
    echo "usage: bookstack-api.sh GET|POST|PUT|DELETE /api/path [<body.json]" >&2
    exit 2
    ;;
esac
[ $# -eq 2 ] || {
  echo "usage: bookstack-api.sh GET|POST|PUT|DELETE /api/path [<body.json]" >&2
  exit 2
}

# shellcheck disable=SC2016 # expands on the host
remote='set -euo pipefail
file=/var/lib/secrets/bookstack-api-token
[ -s "$file" ] || { echo "bookstack-api: $file is missing on this host" >&2; exit 1; }
opts=(-sS --fail-with-body -X "$1" -H "Accept: application/json")
[ "$3" = 1 ] && opts+=(-H "Content-Type: application/json" --data-binary @-)
curl -K <(printf "header = \"Authorization: Token %s\"\n" "$(cat "$file")") "${opts[@]}" "http://127.0.0.1$2"'

command=$(printf '%q ' sudo bash -c "$remote" bookstack-api "$1" "$2" "$body")
if [ "$body" = 1 ]; then
  # shellcheck disable=SC2029 # already shell-quoted
  ssh -o BatchMode=yes "$host" "$command"
else
  # shellcheck disable=SC2029
  ssh -n -o BatchMode=yes "$host" "$command"
fi
