# shellcheck shell=bash
# Vaultwarden helpers (Bitwarden CLI) shared by the scripts. Keys are secure notes in
# the folder "nixos": "nixos-age/<name>" (age key files) and "nixos-deploy/ssh" (the
# deploy SSH key).
#
# They live in a dedicated Vaultwarden account, not your personal one. The CLI keeps
# that account in its own profile directory, so a session for it opens nothing else:
#   NIXOS_BW_DIR      profile directory (default ~/.config/bw-nixos)
#   NIXOS_BW_SESSION  session for that account. If it is unset or locked, the first
#                     unlocked one of BW_SESSION_NIXOS and $XDG_RUNTIME_DIR/bw-session-nixos
#                     (both written by the bwunlock_nixos fish function), then BW_SESSION.
# One-time setup and unlocking: see "Keys" in README.md.

NIXOS_BW_DIR="${NIXOS_BW_DIR:-$HOME/.config/bw-nixos}"

# Every bw call in the scripts goes to the dedicated account.
bw() {
  BITWARDENCLI_APPDATA_DIR="$NIXOS_BW_DIR" BW_SESSION="${NIXOS_BW_SESSION:-${BW_SESSION:-}}" command bw "$@"
}

# vault_session_unlocked <session>: true if that session opens the nixos account
vault_session_unlocked() {
  [ -n "$1" ] || return 1
  [ "$(BITWARDENCLI_APPDATA_DIR="$NIXOS_BW_DIR" BW_SESSION="$1" command bw status 2>/dev/null |
    jq -r .status 2>/dev/null)" = unlocked ]
}

vault_require_unlocked() {
  local s file="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bw-session-nixos"
  for s in "${NIXOS_BW_SESSION:-}" "${BW_SESSION_NIXOS:-}" "$(cat "$file" 2>/dev/null)" "${BW_SESSION:-}"; do
    if vault_session_unlocked "$s"; then
      NIXOS_BW_SESSION="$s"
      return 0
    fi
  done
  cat >&2 <<EOF
error: the nixos Vaultwarden account is not unlocked (profile \$NIXOS_BW_DIR = $NIXOS_BW_DIR).
Run bwunlock_nixos (fish) and try again, or unlock it for this one command; your own
BW_SESSION and bw profile are left alone:
  NIXOS_BW_SESSION="\$(BITWARDENCLI_APPDATA_DIR=$NIXOS_BW_DIR bw unlock --raw)" $0 [same arguments]
or for the rest of this shell:
  export NIXOS_BW_SESSION="\$(BITWARDENCLI_APPDATA_DIR=$NIXOS_BW_DIR bw unlock --raw)"
First time only:
  BITWARDENCLI_APPDATA_DIR=$NIXOS_BW_DIR bw config server https://vault.<id-domain>
  BITWARDENCLI_APPDATA_DIR=$NIXOS_BW_DIR bw login <nixos account email>
EOF
  exit 1
}

# vault_note_id <name>: id of the item with exactly this name, or nothing
vault_note_id() {
  bw list items --search "$1" 2>/dev/null |
    jq -r --arg n "$1" '[.[] | select(.name == $n)] | if length > 1 then error("several items named \($n)") else (.[0].id // empty) end'
}

# vault_get_note <name> <file>: write the note text to <file> (0600); 1 if there is none
vault_get_note() {
  local id
  id="$(vault_note_id "$1")"
  [ -n "$id" ] || return 1
  (umask 077 && bw get notes "$id" >"$2")
}

# vault_put_note <name> <file>: create a secure note <name> in folder "nixos" from <file>
vault_put_note() {
  local folder
  folder="$(bw list folders | jq -r '.[] | select(.name == "nixos") | .id' | head -1)"
  if [ -z "$folder" ]; then
    folder="$(bw get template folder | jq '.name = "nixos"' | bw encode | bw create folder | jq -r .id)"
  fi
  bw get template item |
    jq --arg n "$1" --arg f "$folder" --rawfile k "$2" \
      '.type = 2 | .secureNote = {type: 0} | .name = $n | .folderId = $f | .notes = $k
       | .login = null | .fields = [] | .reprompt = 0' |
    bw encode | bw create item >/dev/null
}

# vault_get_key / vault_put_key <name> <file>: the age key "nixos-age/<name>"
vault_get_key() {
  vault_get_note "nixos-age/$1" "$2" || return 1
  grep -q '^AGE-SECRET-KEY-' "$2" || { echo "error: nixos-age/$1 does not hold an age key" >&2; exit 1; }
}
vault_put_key() { vault_put_note "nixos-age/$1" "$2"; }
