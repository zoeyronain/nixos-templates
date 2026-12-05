#!/usr/bin/env bash
# Leak guard for this PUBLIC repo. Used by .githooks/pre-commit, .githooks/pre-push
# and CI (.github/workflows/leak-check.yml).
#
#   scripts/leak-check.sh --staged          what `git commit` is about to record
#   scripts/leak-check.sh --range A..B      every commit in a range (pre-push)
#   scripts/leak-check.sh --all             every tracked file + full history (CI)
#
# Refuses:
#   - plaintext-secret file types (.env, *.key, *.pem, *.ini, sqlite, ...) anywhere but
#     <template>/nixos/secrets/
#   - anything in <template>/nixos/secrets/ that is not sops-encrypted
#   - site values (LAN prefix, domains, e-mail addresses) from the private site repo's
#     denylist.txt, also in regex-escaped form (\. stripped before matching)
#   - any other e-mail address (noreply/example addresses are fine)
#   - files over 5 MB
#   - credentials gitleaks recognises (config: .gitleaks.toml)
# Findings print as path:line and the rule only - never the matched text - so CI
# logs of this public repo cannot leak what the check is protecting.
#
# Denylist: $LEAK_DENYLIST (the patterns themselves; CI gets them from a repository
# secret), else $LEAK_DENYLIST_FILE, else ~/projects/nixos-site/denylist.txt.
# Without one the check fails, unless LEAK_ALLOW_NO_DENYLIST=1.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

mode="${1:---staged}"
range="${2:-}"
fail=0
finding() {
  printf 'leak-check: %s\n' "$*" >&2
  fail=1
}

# ---- denylist ---------------------------------------------------------------
deny="$(mktemp)"
trap 'rm -f "$deny"' EXIT
if [ -n "${LEAK_DENYLIST:-}" ]; then
  printf '%s\n' "$LEAK_DENYLIST" >"$deny"
elif [ -r "${LEAK_DENYLIST_FILE:-$HOME/projects/nixos-site/denylist.txt}" ]; then
  cat "${LEAK_DENYLIST_FILE:-$HOME/projects/nixos-site/denylist.txt}" >"$deny"
elif [ "${LEAK_ALLOW_NO_DENYLIST:-0}" != 1 ]; then
  finding "no denylist (set LEAK_DENYLIST_FILE or clone the private nixos-site repo to ~/projects/nixos-site)"
  exit 1
fi
sed -i '/^#/d; /^[[:space:]]*$/d' "$deny"

secret_name='(^|/)\.env(\.[^/]*)?$|\.env$|\.(key|pem|p12|pfx|ini|kdbx|sqlite[0-9]*|sqlite-(wal|shm)|db)$|(^|/)(id_rsa|id_ecdsa|id_ed25519|keys\.txt|\.htpasswd|\.netrc|credentials\.json)$'
email='[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}'
email_ok='noreply|no-reply|@example\.(com|org|net)|^git@github\.com|@users\.noreply\.github\.com|@localhost'

# check_blob <path> <file with the content> <label>
check_blob() {
  local path="$1" file="$2" label="$3" n
  if [[ "$path" =~ ^[^/]+/nixos/secrets/[^/]+$ ]]; then
    if ! grep -q 'ENC\[AES256_GCM' "$file" || ! grep -qE '"sops"|^sops:|^sops_version=' "$file"; then
      finding "$label$path: in secrets/ but not sops-encrypted (encrypt it with sops, see scripts/pull-secrets.sh)"
    fi
    return # encrypted content: nothing readable to scan
  fi
  if [[ "$path" =~ $secret_name ]]; then
    finding "$label$path: secret-type file outside <template>/nixos/secrets/ (encrypt it there instead)"
  fi
  if [ "$(wc -c <"$file")" -gt 5242880 ]; then
    finding "$label$path: larger than 5 MB"
  fi
  grep -qI . "$file" 2>/dev/null || return 0 # binary or empty: no text checks
  if [ -s "$deny" ]; then
    n=0
    while IFS= read -r pat; do
      n=$((n + 1))
      sed 's/\\//g' "$file" | grep -nE -- "$pat" | cut -d: -f1 | while read -r line; do
        printf 'leak-check: %s%s:%s: site value (denylist rule %d) - use site.* in Nix, $VARS from site-vars.sh in scripts, <placeholders> in docs\n' \
          "$label" "$path" "$line" "$n" >&2
        echo x
      done | grep -q x && fail=1
    done <"$deny"
  fi
  grep -noE -- "$email" "$file" | grep -vE -- "$email_ok" | cut -d: -f1 | sort -u | while read -r line; do
    printf 'leak-check: %s%s:%s: e-mail address\n' "$label" "$path" "$line" >&2
    echo x
  done | grep -q x && fail=1
  return 0
}

blob="$(mktemp)"
trap 'rm -f "$deny" "$blob"' EXIT

case "$mode" in
--staged)
  while IFS= read -r -d '' p; do
    git show ":$p" >"$blob"
    check_blob "$p" "$blob" ""
  done < <(git diff --cached --name-only --diff-filter=ACMR -z)
  gl=(git --pre-commit --staged)
  ;;
--range)
  [ -n "$range" ] || { echo "usage: $0 --range A..B" >&2; exit 2; }
  for c in $(git rev-list "$range"); do
    while IFS= read -r -d '' p; do
      git show "$c:$p" >"$blob"
      check_blob "$p" "$blob" "${c:0:9} "
    done < <(git diff-tree --no-commit-id --root -r --name-only --diff-filter=ACMR -z "$c")
  done
  gl=(git "--log-opts=$range")
  ;;
--all)
  while IFS= read -r -d '' p; do
    [ -f "$p" ] && check_blob "$p" "$p" ""
  done < <(git ls-files -z)
  gl=(git)
  ;;
*)
  echo "usage: $0 --staged | --range A..B | --all" >&2
  exit 2
  ;;
esac

if command -v gitleaks >/dev/null 2>&1; then
  gitleaks_cmd=(gitleaks)
else
  gitleaks_cmd=(nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#gitleaks -c gitleaks)
fi
if ! "${gitleaks_cmd[@]}" "${gl[@]}" --no-banner --redact --config .gitleaks.toml . >&2; then
  finding "gitleaks found a credential (output above, redacted)"
fi

if [ "$fail" -ne 0 ]; then
  echo "leak-check: refused. Nothing secret or site-specific may enter this public repo." >&2
  exit 1
fi
echo "leak-check: ok ($mode${range:+ $range})" >&2
