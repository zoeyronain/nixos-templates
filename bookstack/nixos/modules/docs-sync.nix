# docs-sync: keeps the BookStack book "PupLab Docs" in step with the private docs repo
# (zoeyronain/GitBooks, documentation/), so nobody has to run the sync by hand.
#
# Every 10 minutes the timer fetches the repo's main branch. When documentation/ changed
# since the last synced commit, it runs the repo's own scripts/bookstack_sync.py, which
# creates and updates pages (it never deletes; pages dropped from SUMMARY.md are only
# listed in the log). Unchanged commits are skipped without touching BookStack.
#
# Secrets (sops, ../secrets; installed to /var/lib/secrets by gitops.nix, root only):
#   gitbooks-deploy-key    read-only deploy key of the docs repo (GitHub: Settings >
#                          Deploy keys, "bookstack docs-sync (read-only)")
#   bookstack-api-token    the same API token scripts/bookstack-api.sh uses
# Both reach the service only as systemd credentials; it runs as a dynamic user.
#
# Logs: journalctl -u docs-sync. Run now: systemctl start docs-sync. Force a full
# re-sync: rm /var/lib/private/docs-sync/last-synced, then start it.
{pkgs, ...}: let
  repo = "github.com:zoeyronain/GitBooks.git"; # ssh as user git (GIT_SSH_COMMAND)
  knownHosts = pkgs.writeText "github-known-hosts" ''
    github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
  '';
  # Drop-in for scripts/bookstack-api.sh (BOOKSTACK_API): same arguments, but runs
  # locally and reads the token from the service credential.
  api = pkgs.writeShellScript "bookstack-api-local" ''
    set -euo pipefail
    opts=(-sS --fail-with-body -X "$1" -H "Accept: application/json")
    case $1 in POST | PUT) opts+=(-H "Content-Type: application/json" --data-binary @-) ;; esac
    exec ${pkgs.curl}/bin/curl \
      -K <(printf 'header = "Authorization: Token %s"\n' "$(cat "$CREDENTIALS_DIRECTORY/api-token")") \
      "''${opts[@]}" "http://127.0.0.1$2"
  '';
in {
  systemd.services.docs-sync = {
    description = "Sync the docs repo into BookStack";
    after = ["network-online.target" "phpfpm-bookstack.service"];
    wants = ["network-online.target"];
    path = [pkgs.git pkgs.openssh pkgs.python3 pkgs.coreutils];
    environment.BOOKSTACK_API = "${api}";
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      StateDirectory = "docs-sync";
      LoadCredential = [
        "deploy-key:/var/lib/secrets/gitbooks-deploy-key"
        "api-token:/var/lib/secrets/bookstack-api-token"
      ];
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
    };
    script = ''
      export HOME="$STATE_DIRECTORY"
      export GIT_SSH_COMMAND="ssh -i $CREDENTIALS_DIRECTORY/deploy-key -o User=git -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${knownHosts}"
      dir="$STATE_DIRECTORY/GitBooks"
      state="$STATE_DIRECTORY/last-synced"

      [ -d "$dir/.git" ] || git clone --quiet --branch main ${repo} "$dir"
      cd "$dir"
      git fetch --quiet origin main
      new=$(git rev-parse FETCH_HEAD)
      old=$(cat "$state" 2>/dev/null || true)
      [ "$new" = "$old" ] && exit 0

      if [ -n "$old" ] && git cat-file -e "$old^{commit}" 2>/dev/null &&
        git diff --quiet "$old" "$new" -- documentation; then
        echo "no documentation changes in ''${old:0:7}..''${new:0:7}"
      else
        git checkout --quiet --force --detach "$new"
        echo "syncing ''${new:0:7}"
        python3 scripts/bookstack_sync.py
      fi
      echo "$new" >"$state"
    '';
  };

  systemd.timers.docs-sync = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitActiveSec = "10min";
    };
  };
}
