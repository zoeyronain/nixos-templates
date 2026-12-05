#!/usr/bin/env bash
# First deployment of a template from this machine (comin takes over afterwards):
#   scripts/deploy.sh <template> [switch|test|boot|dry-activate]   (default: switch)
#
# Builds locally and activates on the host over SSH as $SSH_USER (default zastra,
# passwordless sudo). Installs the host's age key from Vaultwarden if it is missing
# (needs an unlocked `bw`). Run scripts/pull-secrets.sh <template> first, and commit +
# push, so the host and comin agree on what is deployed.
#
# SSH uses only ~/.ssh/nixos-deploy. A running host learns that key from this very
# deploy, so its first run needs your usual key once:
#   BOOTSTRAP_SSH=1 scripts/deploy.sh <template>
set -euo pipefail
t="${1:?usage: $0 <template> [switch|test|boot|dry-activate]}"
action="${2:-switch}"
cd "$(dirname "$0")/.."
[ -f "$t/nixos/flake.nix" ] || { echo "no template $t" >&2; exit 1; }
if [ "$t" = incus ] && [ "${INCUS_PROXMOX:-0}" != 1 ]; then
  cat >&2 <<'EOF'
error: the live incus host is the libvirt VM on the desktop (nixosConfigurations.incus-desktop).
  It boots from the desktop's /nix/store and is updated with:
    cd incus/nixos && ./scripts/libvirt-define.sh && virsh -c qemu:///system shutdown incus
    # wait for it to stop, then: virsh -c qemu:///system start incus
  nixosConfigurations.incus is the Proxmox VM image (scripts/install-vm.sh). To deploy it
  to a running Proxmox incus VM anyway, set INCUS_PROXMOX=1.
EOF
  exit 1
fi
# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"
var="IP_$(tr 'a-z-' 'A-Z_' <<<"$t")"
ip="${!var:?no address for $t in site-vars.sh ($var)}"

target="${SSH_USER:-zastra}@$ip"
# shellcheck source=scripts/lib-ssh.sh
. scripts/lib-ssh.sh   # deploy key only; BOOTSTRAP_SSH=1 for the host's first deploy
deploy_ssh_check "$target" || exit 1

if [ ! -s "$t/nixos/secrets/nix-access-tokens" ]; then
  echo "warning: $t has no secrets/nix-access-tokens - comin on the host will not be able to fetch the private site input" >&2
fi

# The host's age key (Vaultwarden: nixos-age/<template>) must be in place before
# this config activates: sops-nix fails every secret without it.
if ! ssh -o BatchMode=yes "$target" 'sudo -n test -s /var/lib/sops-nix/key.txt'; then
  if ! command -v bw >/dev/null || ! command -v jq >/dev/null; then
    exec nix --extra-experimental-features 'nix-command flakes' shell \
      nixpkgs#bitwarden-cli nixpkgs#jq -c "$0" "$@"
  fi
  # shellcheck source=scripts/lib-vault.sh
  . scripts/lib-vault.sh
  vault_require_unlocked
  keyfile="$(mktemp)"
  trap 'shred -u "$keyfile" 2>/dev/null || true' EXIT
  vault_get_key "$t" "$keyfile" || { echo "error: no nixos-age/$t in the vault - run scripts/age-keys.sh $t" >&2; exit 1; }
  ssh -o BatchMode=yes "$target" \
    'sudo -n install -d -m 0700 /var/lib/sops-nix && sudo -n install -m 0400 /dev/stdin /var/lib/sops-nix/key.txt' <"$keyfile"
  echo "installed $t's age key at /var/lib/sops-nix/key.txt"
fi

# Inside a git repo a flake only sees tracked files: new secrets must be added.
if git status --porcelain -- "$t/nixos" | grep -q '^??'; then
  echo "error: untracked files in $t/nixos (git add them, e.g. new secrets):" >&2
  git status --porcelain -- "$t/nixos" | grep '^??' >&2
  exit 1
fi

NIX_CONFIG="access-tokens = github.com=$(gh auth token)
experimental-features = nix-command flakes${NIX_CONFIG:+
$NIX_CONFIG}"
export NIX_CONFIG
if command -v nixos-rebuild >/dev/null 2>&1; then
  rebuild=(nixos-rebuild)
else
  rebuild=(nix run nixpkgs#nixos-rebuild-ng --)
fi
"${rebuild[@]}" "$action" --flake "$PWD/$t/nixos#$t" \
  --target-host "$target" --sudo
