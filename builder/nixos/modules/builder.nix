# What this host is for: it runs scripts/cache-build.sh (every 2 minutes: builds every
# host's system for a new main commit, copies them into the LAN cache, moves `built`,
# starts the SBOM upload) and scripts/flake-update.sh (Sundays 04:00: the weekly input
# update PR). Both used to be systemd user timers on the admin machine, which is not
# on overnight; the units here are the same ones (../../../scripts/*.service and
# *.timer), run as the user `builder` with a GitHub token from sops instead of a
# logged-in `gh`.
#
# Secrets (sops, ../secrets/; created by hand, never printed):
#   gh-env            GH_TOKEN=<fine-grained token>: write on nixos-templates (push
#                     `built`, open PRs), read on the private nixos-site repo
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

  # Before each run: the token becomes gh's stored login (the transient SBOM unit has
  # no GH_TOKEN, it reads this), the script clone exists (the scripts update it
  # themselves afterwards) and the site clone is current (site-vars.sh).
  prepare = name:
    pkgs.writeShellScript "builder-prepare-${name}" ''
      set -euo pipefail
      printf '%s' "$GH_TOKEN" | env -u GH_TOKEN gh auth login --hostname github.com --with-token --insecure-storage
      git_() { git -c credential.helper= -c credential.helper='!gh auth git-credential' "$@"; }
      work=$HOME/.cache/${name}
      mkdir -p "$work" ${home}/projects
      [ -d "$work/repo/.git" ] || git_ clone -q ${repoUrl} "$work/repo"
      if [ -d ${siteDir}/.git ]; then
        git_ -C ${siteDir} pull -q --ff-only
      else
        git_ clone -q ${siteUrl} ${siteDir}
      fi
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
      ExecStart = "%h/.cache/${name}/repo/scripts/${script}";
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

  # ~/.config/nixos-cache-build/dtrack-api-key, where sbom-upload.sh looks by default.
  systemd.tmpfiles.rules = [
    "d ${home}/.config 0755 ${user} users -"
    "d ${home}/.config/nixos-cache-build 0700 ${user} users -"
    "L+ ${home}/.config/nixos-cache-build/dtrack-api-key - - - - ${secrets}/dtrack-api-key"
  ];

  # The three secrets are read by the builder user, not root (gitops.nix links every
  # file in ../secrets to /var/lib/secrets as root-owned by default).
  gitops.secretOptions = lib.genAttrs ["gh-env" "nixos-deploy" "dtrack-api-key"] (_: {
    owner = user;
    mode = "0400";
  });

  # Builds here are the point of this host: a few at a time, all cores, and the store
  # kept from filling the disk during a long run.
  nix.settings = {
    max-jobs = 2;
    cores = 8;
    min-free = 20 * 1024 * 1024 * 1024; # start collecting garbage below 20 GiB free...
    max-free = 60 * 1024 * 1024 * 1024; # ...until 60 GiB are free
    accept-flake-config = true;
  };
}
