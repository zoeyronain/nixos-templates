#!/usr/bin/env bash
# First deploy of every host, one at a time, with a check and a pause after each.
#
#   scripts/rollout.sh                 # all hosts not done yet, in the order below
#   scripts/rollout.sh nitter media    # just these, in this order
#
# For each host it:
#   1. picks the SSH login: the deploy key if the host already accepts it, otherwise
#      your usual key (BOOTSTRAP_SSH=1; this deploy authorises the deploy key)
#   2. asks: deploy / test first / skip / quit. Your answer at the first host
#      (deploy or test first) is reused for the rest of the run without asking
#      again; skip and quit only ever apply to that one host. Set
#      ROLLOUT_ACTION=deploy or ROLLOUT_ACTION=test to skip the question entirely.
#   3. runs scripts/deploy.sh (installs the age key from Vaultwarden if missing, switches)
#   4. checks the host with the deploy key: sops secrets installed, comin running,
#      no failed units, reboot needed or not
#   5. records it as done, so a rerun carries on where you stopped
#
# With a reused answer it carries straight on to the next host, but it still stops
# and asks whenever something goes wrong (unreachable, failed deploy, failed check).
#
# Done hosts are listed in ~/.local/state/nixos-templates/rollout-done (delete a line
# to do that host again). Run it from an up-to-date main, with the Bitwarden CLI
# nixos Vaultwarden account unlocked (NIXOS_BW_SESSION; see "Keys" in README.md).
set -euo pipefail

if ! command -v bw >/dev/null || ! command -v jq >/dev/null; then
  exec nix --extra-experimental-features 'nix-command flakes' shell \
    nixpkgs#bitwarden-cli nixpkgs#jq -c "$0" "$@"
fi

cd "$(dirname "$0")/.."

# Least critical first. Later: SSO, then DNS one at a time, then the reverse proxy,
# and Vaultwarden last, since the age keys come from it.
ORDER=(
  thelounge nitter uptimekuma twingate-connector immich media nextcloud
  amp fluxer monitoring authentik technitium pihole edge vaultwarden
)
# Not incus: the live one is the libvirt VM on the desktop, updated with
# incus/nixos/scripts/libvirt-define.sh (see scripts/deploy.sh).
if [ $# -gt 0 ]; then ORDER=("$@"); fi

state="${XDG_STATE_HOME:-$HOME/.local/state}/nixos-templates/rollout-done"
mkdir -p "$(dirname "$state")"
touch "$state"

# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
# shellcheck source=scripts/lib-vault.sh
. scripts/lib-vault.sh
vault_require_unlocked

# The hosts should get exactly what comin will see on main.
git fetch -q origin main
if [ "$(git branch --show-current)" != main ]; then
  echo "error: switch to main first (git switch main)" >&2; exit 1
fi
if [ -n "$(git status --porcelain)" ]; then
  echo "error: the working tree has changes; commit or stash them first:" >&2
  git status --short >&2; exit 1
fi
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
  echo "error: main is not the same as origin/main; run: git pull --ff-only" >&2; exit 1
fi

key="${NIXOS_DEPLOY_KEY:-$HOME/.ssh/nixos-deploy}"
DEPLOY_SSH=(ssh -F none -i "$key" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new
  -o BatchMode=yes -o ConnectTimeout=10)
USUAL_SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10)

bold() { printf '\n\033[1m%s\033[0m\n' "$*"; }
ask() { # ask <prompt> <allowed letters>: prints the chosen letter
  local a
  while true; do
    read -rp "$1 " a </dev/tty
    a="${a:0:1}"; a="${a,,}"
    [[ -n "$a" && "$2" == *"$a"* ]] && { echo "$a"; return; }
  done
}

verify() { # verify <user@ip>: 0 if the host looks healthy
  "${DEPLOY_SSH[@]}" "$1" 'bash -s' <<'EOF'
ok=0
r=$(systemctl show -p Result --value sops-install-secrets.service 2>/dev/null)
n=$(sudo -n find /run/secrets/ -mindepth 1 -maxdepth 1 2>/dev/null | wc -l)
if [ "$r" = success ]; then echo "  sops secrets   ok ($n in /run/secrets)"
else echo "  sops secrets   PROBLEM (sops-install-secrets: ${r:-not run})"; ok=1; fi
if sudo -n test -s /run/secrets/nix-access-tokens; then echo "  site token     ok"
else echo "  site token     missing (comin cannot fetch the private site input)"; ok=1; fi
if [ "$(systemctl is-active comin)" = active ]; then echo "  comin          running"
else echo "  comin          NOT running"; ok=1; fi
failed=$(systemctl --failed --no-legend --plain | awk '{print $1}')
if [ -z "$failed" ]; then echo "  failed units   none"
else echo "  failed units   $(echo $failed)"; ok=1; fi
if [ "$(readlink /run/booted-system/kernel)" != "$(readlink /run/current-system/kernel)" ]; then
  echo "  reboot         recommended (new kernel), when convenient"
fi
exit $ok
EOF
}

# The answer reused for every host after the first: d (deploy) or t (test first).
case "${ROLLOUT_ACTION:-}" in
"") auto="" ;;
d | deploy) auto=d ;;
t | test) auto=t ;;
*) echo "error: ROLLOUT_ACTION must be deploy or test" >&2; exit 1 ;;
esac

done_count=0
for t in "${ORDER[@]}"; do
  [ -f "$t/nixos/flake.nix" ] || { echo "no template $t - skipped" >&2; continue; }
  if grep -qx "$t" "$state"; then echo "$t: already done"; done_count=$((done_count + 1)); continue; fi

  var="IP_$(tr 'a-z-' 'A-Z_' <<<"$t")"
  ip="${!var:-}"
  [ -n "$ip" ] || { echo "$t: no address in site-vars.sh ($var) - skipped" >&2; continue; }
  target="${SSH_USER:-zastra}@$ip"

  bold "== $t ($ip)"
  if "${DEPLOY_SSH[@]}" "$target" true 2>/dev/null; then
    boot=0; echo "  login: deploy key"
  elif "${USUAL_SSH[@]}" "$target" true 2>/dev/null; then
    boot=1; echo "  login: your usual key (first deploy; it authorises the deploy key)"
  else
    echo "  cannot reach $target over SSH"
    [ "$(ask "[s]kip or [q]uit?" sq)" = q ] && break
    continue
  fi

  if [ -n "$auto" ]; then
    choice="$auto"
    echo "  $( [ "$auto" = d ] && echo deploy || echo "test first") (your first answer; Ctrl-C to stop)"
  else
    choice="$(ask "[d]eploy, [t]est first, [s]kip, [q]uit? (deploy/test is then used for every host)" dtsq)"
    case "$choice" in d | t) auto="$choice" ;; esac
  fi
  case "$choice" in
  q) break ;;
  s) continue ;;
  t)
    tested=0
    if BOOTSTRAP_SSH=$boot scripts/deploy.sh "$t" test; then
      verify "$target" && tested=1
    else
      echo "  test activation FAILED (see above)"
    fi
    if [ "$tested" = 1 ]; then
      echo "  test looks right - switching for real"
    else
      case "$(ask "Problems in the test. [d]eploy anyway, [s]kip, [q]uit:" dsq)" in
      s) continue ;;
      q) break ;;
      esac
    fi
    ;;
  esac

  while ! BOOTSTRAP_SSH=$boot scripts/deploy.sh "$t" switch; do
    echo "  deploy FAILED (see above)"
    case "$(ask "[r]etry, [s]kip, [q]uit?" rsq)" in
    r) continue ;;
    s) continue 2 ;;
    q) break 2 ;;
    esac
  done

  echo "  checking $t with the deploy key..."
  if verify "$target"; then
    echo "$t" >>"$state"; done_count=$((done_count + 1))
    echo "  $t done"
  else
    case "$(ask "Problems on $t. Mark it [d]one anyway, leave it [o]pen, or [q]uit?" doq)" in
    d) echo "$t" >>"$state"; done_count=$((done_count + 1)) ;;
    q) break ;;
    esac
  fi
done

bold "Done: $done_count of ${#ORDER[@]} hosts (list: $state)"
left=()
for t in "${ORDER[@]}"; do grep -qx "$t" "$state" || left+=("$t"); done
[ ${#left[@]} -eq 0 ] || echo "Left: ${left[*]}  - run scripts/rollout.sh again to continue"
