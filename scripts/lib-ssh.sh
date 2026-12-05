# shellcheck shell=bash
# SSH for the deployment scripts: only the dedicated deploy key, never your other keys.
#
#   NIXOS_DEPLOY_KEY   private key (default ~/.ssh/nixos-deploy; Vaultwarden: nixos-deploy/ssh)
#   BOOTSTRAP_SSH=1    one-off: log in with your usual SSH keys/agent instead, for a
#                      running host that does not know the deploy key yet (its first
#                      deploy of these configs authorises it)
#
# Sourcing this wraps `ssh` and `scp` and sets NIX_SSHOPTS (nixos-rebuild) and
# DEPLOY_SSH_ARGS (extra arguments for nixos-anywhere).

DEPLOY_KEY="${NIXOS_DEPLOY_KEY:-$HOME/.ssh/nixos-deploy}"
if [ "${BOOTSTRAP_SSH:-0}" = 1 ]; then
  echo "note: BOOTSTRAP_SSH=1 - using your usual SSH keys for this run" >&2
  DEPLOY_SSH_OPTS=()
  # shellcheck disable=SC2034
  DEPLOY_SSH_ARGS=()
else
  if [ ! -r "$DEPLOY_KEY" ]; then
    echo "error: deploy key $DEPLOY_KEY not found (restore it from Vaultwarden: nixos-deploy/ssh)" >&2
    exit 1
  fi
  # -F none: your ~/.ssh/config may add its own IdentityFile, which IdentitiesOnly
  # would still offer. accept-new: trust a new host (e.g. a fresh installer) on first
  # use, but still refuse a changed host key.
  DEPLOY_SSH_OPTS=(-F none -i "$DEPLOY_KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new)
  # shellcheck disable=SC2034 # used by the scripts that source this file
  DEPLOY_SSH_ARGS=(-i "$DEPLOY_KEY")
fi
export NIX_SSHOPTS="${DEPLOY_SSH_OPTS[*]}${NIX_SSHOPTS:+ $NIX_SSHOPTS}"

ssh() { command ssh "${DEPLOY_SSH_OPTS[@]}" "$@"; }
scp() { command scp "${DEPLOY_SSH_OPTS[@]}" "$@"; }

# deploy_ssh_check <user@host>: explain the bootstrap path when the key is refused
deploy_ssh_check() {
  if ! ssh -o BatchMode=yes -o ConnectTimeout=10 "$1" true 2>/dev/null; then
    if [ "${BOOTSTRAP_SSH:-0}" != 1 ]; then
      echo "error: $1 refused the deploy key or is unreachable. If the host has not had" >&2
      echo "  these configs deployed yet, rerun once with BOOTSTRAP_SSH=1 (uses your usual key)." >&2
    else
      echo "error: cannot reach $1 over SSH" >&2
    fi
    return 1
  fi
}
