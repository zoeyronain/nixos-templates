# What this host is for: it runs scripts/cache-build.sh (every 2 minutes: builds every
# host's system for a new main commit, copies them into the LAN cache, moves `built`,
# starts the SBOM upload) and scripts/flake-update.sh (Sundays 04:00: the weekly input
# update PR). Both used to be systemd user timers on the admin machine, which is not
# on overnight; the units here are the same ones (../../../scripts/*.service and
# *.timer), run as the user `builder` with a GitHub token from sops instead of a
# logged-in `gh`.
#
# Secrets (sops, ../secrets/; created by hand, never printed):
#   gh-env            GH_TOKEN=<fine-grained token> for nixos-templates only: Contents
#                     and Pull requests read/write (push `built`, open PRs). A
#                     fine-grained token has one level for all its repositories, so the
#                     read access to the private nixos-site repo comes from the next one.
#   nix-access-tokens `access-tokens = github.com=<token>`, read on nixos-site: the site
#                     clone below and Nix's fetch of the private `site` input. The scripts
#                     put their own `gh auth token` first and append $NIX_CONFIG after
#                     it, so this one (set by `run` below) is the one Nix uses.
#   nixos-deploy      private half of the deploy SSH key (logs in to the cache CT)
#   dtrack-api-key    Dependency-Track team `cache-build` key (SBOM upload)
{
  config,
  lib,
  pkgs,
  ...
}: let
  user = "builder";
  home = "/var/lib/builder";
  secrets = "/var/lib/secrets";
  repoUrl = "https://github.com/zoeyronain/nixos-templates.git";
  siteUrl = "https://github.com/zoeyronain/nixos-site.git";

  # The scripts' default for SITE_VARS is ~/projects/nixos-site/site-vars.sh and for
  # the Dependency-Track key ~/.config/nixos-cache-build/dtrack-api-key. The SBOM
  # upload runs as its own transient unit (systemd-run --user) that inherits neither
  # this service's environment nor its token, so the defaults are made to resolve.
  siteDir = "${home}/projects/nixos-site";
  # gitops.nix links this one secret to sops-nix's default path, not to ${secrets}.
  nixTokens = config.sops.secrets."nix-access-tokens".path;

  runtimePath = with pkgs; [
    bash
    coreutils
    diffutils
    findutils
    gawk
    gh
    git
    gnugrep
    gnused
    curl
    jq
    nix
    nvd
    openssh
    systemd
    util-linux
  ];

  # Before each run: the script clone exists (the scripts update it themselves
  # afterwards) and the site clone is current (site-vars.sh). gh uses GH_TOKEN from the
  # environment; nothing is stored in ~/.config/gh.
  prepare = name:
    pkgs.writeShellScript "builder-prepare-${name}" ''
      set -euo pipefail
      git_() { git -c credential.helper= -c credential.helper='!gh auth git-credential' "$@"; }
      # nixos-site: the read-only token, passed as a header through the environment
      # (not on the command line, not stored in the clone's config)
      read_token=$(sed -n 's/^access-tokens = github.com=//p' ${nixTokens})
      [ -n "$read_token" ] || { echo "no github.com token in ${nixTokens}" >&2; exit 1; }
      site_git() {
        GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=credential.helper GIT_CONFIG_VALUE_0= \
          GIT_CONFIG_KEY_1=http.extraHeader \
          GIT_CONFIG_VALUE_1="Authorization: Basic $(printf 'x-access-token:%s' "$read_token" | base64 -w0)" \
          git "$@"
      }
      work=$HOME/.cache/${name}
      mkdir -p "$work" ${home}/projects
      [ -d "$work/repo/.git" ] || git_ clone -q ${repoUrl} "$work/repo"
      if [ -d ${siteDir}/.git ]; then
        # a failed pull (network, non-fast-forward) must not stop the builds: keep the old copy
        site_git -C ${siteDir} pull -q --ff-only || echo "warning: site pull failed, using the existing clone" >&2
      else
        site_git clone -q ${siteUrl} ${siteDir}
      fi
    '';

  # Runs the clone's script with the site-read token as NIX_CONFIG (see the header).
  run = name: script:
    pkgs.writeShellScript "builder-run-${script}" ''
      set -euo pipefail
      NIX_CONFIG=$(cat ${nixTokens})
      [ -n "$NIX_CONFIG" ] || { echo "${nixTokens} is empty" >&2; exit 1; }
      export NIX_CONFIG
      exec "$HOME/.cache/${name}/repo/scripts/${script}"
    '';

  # What the builder alerts (monitoring/nixos/modules/builder-alerts.yml) are computed
  # from, written for node-exporter's textfile collector every 5 minutes: the commit
  # time of `main` and of `built` (fetched anonymously, the repo is public) and the time
  # of this check. If `built` stays behind `main`, or this stops, monitoring alerts.
  statusDir = "/var/lib/prometheus-node-exporter-text";
  status = pkgs.writeShellScript "builder-status" ''
    set -euo pipefail
    dir=''${STATUS_DIR:-${statusDir}}
    repo=''${STATUS_REPO:-${home}/.cache/builder-status/repo.git}
    [ -d "$repo" ] || git init -q --bare "$repo"
    git -C "$repo" fetch -q --depth=1 ${repoUrl} '+refs/heads/main:refs/heads/main' '+refs/heads/built:refs/heads/built'
    main=$(git -C "$repo" log -1 --format=%ct main)
    built=$(git -C "$repo" log -1 --format=%ct built)
    tmp=$(mktemp -p "$dir" .builder.XXXXXX)
    cat >"$tmp" <<EOF
    # HELP builder_commit_timestamp_seconds Commit time of a branch tip in nixos-templates.
    # TYPE builder_commit_timestamp_seconds gauge
    builder_commit_timestamp_seconds{branch="main"} $main
    builder_commit_timestamp_seconds{branch="built"} $built
    # HELP builder_last_check_timestamp_seconds When this check last succeeded.
    # TYPE builder_last_check_timestamp_seconds gauge
    builder_last_check_timestamp_seconds $(date +%s)
    EOF
    chmod 0644 "$tmp"
    mv "$tmp" "$dir/builder.prom"
  '';

  mkService = {
    description,
    name,
    script,
    timeout,
  }: {
    inherit description;
    path = runtimePath;
    unitConfig.ConditionUser = user; # system-wide user units: only for this user
    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = "${secrets}/gh-env";
      Environment = ["NIXOS_DEPLOY_KEY=${secrets}/nixos-deploy"];
      ExecStartPre = prepare name;
      ExecStart = run name script;
      Nice = 10;
      IOSchedulingClass = "idle";
      TimeoutStartSec = timeout;
    };
  };
in {
  users.users.${user} = {
    isNormalUser = true;
    inherit home;
    createHome = true;
    linger = true; # the user manager (and its timers) runs without a login
    description = "Runs cache-build and flake-update";
  };

  programs.git = {
    enable = true;
    config.user = {
      name = "NixOS builder";
      email = "builder@users.noreply.github.com";
    };
  };

  systemd.user.services.cache-build = mkService {
    description = "Build the NixOS hosts' systems into the LAN cache, then move `built`";
    name = "nixos-cache-build";
    script = "cache-build.sh";
    timeout = "3h";
  };
  systemd.user.timers.cache-build = {
    description = "Check main for commits to build into the LAN cache";
    wantedBy = ["timers.target"];
    unitConfig.ConditionUser = user;
    timerConfig = {
      OnBootSec = "2min";
      OnUnitInactiveSec = "2min";
    };
  };

  systemd.user.services.flake-update = mkService {
    description = "Update the NixOS host flakes' inputs and open/refresh the flake-update PR";
    name = "nixos-flake-update";
    script = "flake-update.sh";
    timeout = "6h";
  };
  systemd.user.timers.flake-update = {
    description = "Weekly flake input update PR (Sunday 04:00)";
    wantedBy = ["timers.target"];
    unitConfig.ConditionUser = user;
    timerConfig = {
      OnCalendar = "Sun *-*-* 04:00:00";
      Persistent = true;
    };
  };

  systemd.services.builder-status = {
    description = "Write the builder's status metrics for node-exporter";
    path = with pkgs; [git coreutils];
    environment.HOME = home;
    serviceConfig = {
      Type = "oneshot";
      User = user;
      ExecStart = status;
    };
  };
  systemd.timers.builder-status = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "1min";
      OnUnitActiveSec = "5min";
    };
  };
  services.prometheus.exporters.node.extraFlags = ["--collector.textfile.directory=${statusDir}"];

  # ~/.config/nixos-cache-build/dtrack-api-key, where sbom-upload.sh looks by default.
  systemd.tmpfiles.rules = [
    "d ${statusDir} 0755 ${user} users -"
    "d ${secrets} 0755 root root -"
    "d ${home}/.config 0755 ${user} users -"
    "d ${home}/.config/nixos-cache-build 0700 ${user} users -"
    "L+ ${home}/.config/nixos-cache-build/dtrack-api-key - - - - ${secrets}/dtrack-api-key"
  ];

  # These secrets are read by the builder user, not root (gitops.nix links every
  # file in ../secrets to /var/lib/secrets as root-owned by default).
  gitops.secretOptions =
    lib.genAttrs ["gh-env" "nixos-deploy" "dtrack-api-key"] (_: {
      owner = user;
      mode = "0400";
    })
    // {
      # nix.conf includes it, so every user's nix runs read it (the admin's too)
      nix-access-tokens = {
        group = "users";
        mode = "0440";
      };
    };

  # Builds here are the point of this host: a few at a time, all cores, and the store
  # kept from filling the disk during a long run.
  nix.settings = {
    max-jobs = 2;
    cores = 4; # per build; with max-jobs = 2 and the 400% quota below, builds leave half the CPUs to pve
    min-free = 20 * 1024 * 1024 * 1024; # start collecting garbage below 20 GiB free...
    max-free = 60 * 1024 * 1024 * 1024; # ...until 60 GiB are free
    accept-flake-config = true;
  };
  # gitops.nix runs the daemon (and so every build) at idle CPU/IO priority so builds
  # yield to the services. Here the builds are the work: normal share (batch), below
  # the other containers' services by nice only.
  nix.daemonCPUSchedPolicy = "batch";
  nix.daemonIOSchedClass = "best-effort";
  systemd.services.nix-daemon.serviceConfig = {
    Nice = 10;
    # Nice alone did not protect pve: a desktop build held all 8 CPUs for 30+ minutes
    # (2026-12-20). The builds run in the daemon's cgroup, so this caps them at 4 CPUs.
    CPUQuota = "400%";
  };
}
