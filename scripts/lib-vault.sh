# shellcheck shell=bash
# Vaultwarden helpers (Bitwarden CLI) shared by the scripts. Keys are secure notes in
# the folder "nixos": "nixos-age/<name>" (age key files) and "nixos-deploy/ssh" (the
# deploy SSH key). Needs an unlocked CLI: export BW_SESSION="$(bw unlock --raw)".

vault_require_unlocked() {
  local status
  status="$(bw status 2>/dev/null | jq -r .status 2>/dev/null || echo unknown)"
  if [ "$status" != unlocked ]; then
    cat >&2 <<'EOF'
error: the Bitwarden CLI is not unlocked. Against your Vaultwarden:
  bw config server https://vault.<id-domain>    # once
  bw login                                      # once
  export BW_SESSION="$(bw unlock --raw)"
then run this again from the same shell.
EOF
    exit 1
  fi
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
