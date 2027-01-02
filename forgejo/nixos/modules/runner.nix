# Forgejo Actions runner for this server's own repositories (label `nixos`).
#
# Jobs run directly on this host (no containers) as a throwaway system user that cannot
# read Forgejo's data or the sops secrets; `nix` works through the daemon. That is fine
# only because sign-up is off and one person owns every repository.
#
# The runner's token is made here at the first start and registered with the local
# Forgejo, so there is nothing to put in sops: delete the token to get a new one.
#
# Commands for the workflows (.forgejo/workflows in each repository):
#   automerge <number> <checked commit>   merge a pull request labelled `automerge`
#   sync-github <owner/repo> <check...>   bring `main` here and on GitHub level; only ever
#                                         adds commits, and runs the check before GitHub
#                                         gets anything
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.forgejo;
  url = "http://127.0.0.1:${toString cfg.settings.server.HTTP_PORT}";
  tokenDir = "/var/lib/forgejo-runner-token";

  # A token is 40 hex digits: the first 16 identify the runner (not secret), and its UUID
  # is those 16 characters as bytes.
  runnerId = "0000000000000001";
  runnerUuid = "30303030-3030-3030-3030-303030303031";

  automerge = pkgs.writeShellApplication {
    name = "automerge";
    excludeShellChecks = ["SC2016"]; # jq programs in single quotes
    runtimeInputs = with pkgs; [curl git jq coreutils];
    text = ''
      number=$1 checked=$2
      api() {
        curl -sS --fail-with-body -H @<(printf 'Authorization: token %s' "$TOKEN") \
          -H 'Content-Type: application/json' "$@"
      }
      pr=${url}/api/v1/repos/$GITHUB_REPOSITORY/pulls/$number
      info=$(api "$pr")
      has() { jq -e "$1" --arg owner "$GITHUB_REPOSITORY_OWNER" --arg sha "$checked" <<<"$info" >/dev/null; }
      skip() { echo "#$number: not merged ($1)"; exit 0; }
      has '.state == "open"' || skip "not open"
      has '.labels | map(.name) | index("automerge")' || skip "no automerge label"
      has '.draft | not' || skip "draft"
      has '.user.login == $owner' || skip "not opened by the owner"
      has '.head.repo_id == .base.repo_id' || skip "from a fork"
      has '.head.sha == $sha' || skip "newer commits, their own run decides"
      # Forgejo refuses a merge by a job through its API (17.0: its push check is not told
      # that the job may write), but accepts a push. So: merge and push here, then mark
      # the pull request as merged (repository setting "allow manual merge").
      auth=$(printf 'x-access-token:%s' "$TOKEN" | base64 -w0)
      here() {
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.extraHeader \
          GIT_CONFIG_VALUE_0="Authorization: Basic $auth" git "$@"
      }
      repo=${url}/$GITHUB_REPOSITORY.git
      base=$(jq -r .base.ref <<<"$info")
      message=$(jq -r '"Merge pull request \"\(.title)\" (#\(.number)) from \(.head.ref) into \(.base.ref)"' <<<"$info")
      dir=$(mktemp -d)
      trap 'rm -rf "$dir"' EXIT
      git init -q -b merge "$dir"
      cd "$dir"
      git config user.name "Forgejo Actions"
      git config user.email noreply@forgejo.org
      merged=
      for _ in 1 2 3; do # again if someone pushed in between
        here fetch -q "$repo" "+refs/heads/$base:refs/remotes/here/base" "+refs/pull/$number/head:refs/remotes/here/head"
        [ "$(git rev-parse here/head)" = "$checked" ] || skip "newer commits, their own run decides"
        git checkout -q --detach here/base
        if git merge-base --is-ancestor "$checked" HEAD; then
          # An earlier run pushed it but could not mark it: the first merge that has it.
          merged=$(git rev-list --ancestry-path --merges --first-parent "$checked..HEAD" | tail -1)
          merged=''${merged:-$checked}
          break
        fi
        if ! git merge -q --no-ff -m "$message" "$checked"; then
          echo "#$number: conflicts with $base" >&2
          exit 1
        fi
        if here push -q "$repo" "HEAD:refs/heads/$base"; then
          merged=$(git rev-parse HEAD)
          break
        fi
      done
      if [ -z "$merged" ]; then
        echo "#$number: could not push the merge" >&2
        exit 1
      fi
      echo "#$number: in $base as ''${merged:0:7}"
      api -X POST "$pr/merge" -d "{\"Do\":\"manually-merged\",\"MergeCommitID\":\"$merged\"}" ||
        echo "#$number: merged, but still shown as open: run scripts/actions-setup.sh again" >&2
    '';
  };

  githubHostKey = pkgs.writeText "github-host-key" ''
    github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
  '';

  sync-github = pkgs.writeShellApplication {
    name = "sync-github";
    runtimeInputs = with pkgs; [git openssh coreutils];
    text = ''
      github=$1
      shift
      dir=$(mktemp -d)
      trap 'rm -rf "$dir"' EXIT
      (umask 077 && printf '%s\n' "$MIRROR_KEY" >"$dir/key")
      auth=$(printf 'x-access-token:%s' "$TOKEN" | base64 -w0)
      here() {
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.extraHeader \
          GIT_CONFIG_VALUE_0="Authorization: Basic $auth" git "$@"
      }
      there() {
        GIT_SSH_COMMAND="ssh -F none -l git -i $dir/key -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${githubHostKey}" \
          git "$@"
      }
      git init -q -b sync "$dir/repo"
      cd "$dir/repo"
      here fetch -q "${url}/$GITHUB_REPOSITORY.git" main:refs/remotes/forgejo/main
      there fetch -q "github.com:$github.git" main:refs/remotes/github/main
      f=$(git rev-parse forgejo/main) g=$(git rev-parse github/main)
      if [ "$f" = "$g" ]; then
        echo "level at ''${f:0:7}"
      elif git merge-base --is-ancestor "$g" "$f"; then
        git checkout -q --detach "$f"
        env -u TOKEN -u MIRROR_KEY "$@"
        there push -q "github.com:$github.git" "$f:refs/heads/main"
        echo "GitHub: ''${g:0:7} -> ''${f:0:7}"
      elif git merge-base --is-ancestor "$f" "$g"; then
        here push -q "${url}/$GITHUB_REPOSITORY.git" "$g:refs/heads/main"
        echo "Forgejo: ''${f:0:7} -> ''${g:0:7}"
      else
        echo "Both sides have commits the other lacks (Forgejo ''${f:0:7}, GitHub ''${g:0:7})." >&2
        echo "Merge them by hand once: git pull --no-rebase github main && git push origin main" >&2
        exit 1
      fi
    '';
  };
in {
  systemd.services.forgejo-runner-token = {
    description = "Make the local Actions runner's token and register it with Forgejo";
    after = ["forgejo.service"];
    requires = ["forgejo.service"];
    before = ["forgejo-runner-local.service"];
    requiredBy = ["forgejo-runner-local.service"];
    environment = {
      HOME = cfg.stateDir;
      FORGEJO_WORK_DIR = cfg.stateDir;
      FORGEJO_CUSTOM = cfg.customDir;
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      User = cfg.user;
      Group = cfg.group;
      StateDirectory = baseNameOf tokenDir;
      StateDirectoryMode = "0700";
      UMask = "0077";
    };
    script = ''
      t=${tokenDir}/token
      if [ ! -s "$t" ]; then
        printf '%s%s' ${runnerId} "$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')" >"$t.new"
        mv "$t.new" "$t"
      fi
      ${lib.getExe cfg.package} forgejo-cli actions register --name local --labels nixos --secret-file "$t"
    '';
  };

  services.forgejo-runner.instances.local = {
    enable = true;
    settings = {
      server.connections.default = {
        inherit url;
        uuid = runnerUuid;
      };
      runner = {
        labels = ["nixos:host"];
        capacity = 2;
        timeout = "30m";
      };
      cache.enabled = false;
    };
    secrets.server.connections.default.token_url = "${tokenDir}/token";
    hostPackages =
      [automerge sync-github config.nix.package]
      ++ (with pkgs; [
        bash
        coreutils
        curl
        diffutils
        file
        findutils
        gawk
        gitleaks
        gnugrep
        gnused
        jq
        nodejs # actions/checkout
      ]);
  };

  # A job must not take the memory or CPU Forgejo needs (the container has 4 GiB).
  systemd.services.forgejo-runner-local.serviceConfig = {
    MemoryMax = "2500M"; # `nix flake check` of a big flake evaluates in 1.7 GB
    Nice = 10;
  };
}
