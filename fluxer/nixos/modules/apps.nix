# Rootless Docker for the "apps" user, plus small helpers the other modules use:
#
#   apps.secrets.<name>  a sops-encrypted file in ../secrets, decrypted to
#                        /run/secrets/<name>. Declared only once the file
#                        exists, so the host builds before secrets are imported.
#   apps.projects.<name> a docker compose project, run by a systemd *user* unit
#                        (compose-<name>.service, user "apps"). Its unit only
#                        runs when every secret it needs is present.
#
# Containers run inside apps' user namespace: container root = host uid 2000
# (apps); container uid N (N>0) = host uid 200000+N-1. Bind-mounted files that a
# non-root container user must read are owned by that mapped uid.
{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkOption types;
  cfg = config.apps;
  docker = config.virtualisation.docker.rootless.package;
  secretPath = name: "/run/secrets/${name}";
  haveSecret = name: builtins.pathExists (../secrets + "/${name}");

  composeCmd = p:
    lib.escapeShellArgs (
      [
        "${docker}/bin/docker"
        "compose"
        "--project-name"
        p.projectName
        "--project-directory"
        p.directory
      ]
      ++ lib.concatMap (f: [
        "--env-file"
        f
      ])
      p.envFiles
      ++ lib.concatMap (f: [
        "--file"
        "${f}"
      ])
      p.composeFiles
    );
in {
  options.apps = {
    live = mkOption {
      type = types.bool;
      default = false;
      description = "Start every compose project at boot. False until cutover.";
    };
    uid = mkOption {
      type = types.int;
      default = 2000;
      readOnly = true;
    };
    subIdStart = mkOption {
      type = types.int;
      default = 200000;
      readOnly = true;
    };
    home = mkOption {
      type = types.str;
      default = "/srv/apps";
      readOnly = true;
    };

    secrets = mkOption {
      default = {};
      type = types.attrsOf (
        types.submodule {
          options = {
            format = mkOption {
              type = types.enum [
                "dotenv"
                "json"
              ];
              default = "dotenv";
            };
            containerUid = mkOption {
              type = types.int;
              default = 0;
              description = "Uid inside the container that reads it (0 = root = apps).";
            };
          };
        }
      );
    };

    projects = mkOption {
      default = {};
      type = types.attrsOf (
        types.submodule (
          {name, ...}: {
            options = {
              projectName = mkOption {
                type = types.str;
                default = name;
              };
              directory = mkOption {type = types.str;};
              composeFiles = mkOption {
                type = types.listOf (types.either types.path types.str);
                default = [];
                description = "Compose files; empty = the directory's own compose file.";
              };
              envFiles = mkOption {
                type = types.listOf types.str;
                default = [];
                description = "Files with values for \${NAME} in the compose files; empty = the directory's own .env.";
              };
              secrets = mkOption {
                type = types.listOf types.str;
                default = [];
              };
            };
          }
        )
      );
    };
  };

  config = {
    # --- User and rootless Docker ---------------------------------------------
    users.groups.apps.gid = cfg.uid;
    users.users.apps = {
      isNormalUser = true;
      inherit (cfg) uid;
      group = "apps";
      inherit (cfg) home;
      createHome = true;
      homeMode = "750";
      linger = true; # user manager (and so dockerd) runs without a login
      autoSubUidGidRange = false;
      subUidRanges = [
        {
          startUid = cfg.subIdStart;
          count = 65536;
        }
      ];
      subGidRanges = [
        {
          startGid = cfg.subIdStart;
          count = 65536;
        }
      ];
    };

    virtualisation.docker.rootless = {
      enable = true;
      setSocketVariable = true;
      daemon.settings = {
        log-driver = "json-file";
        log-opts = {
          max-size = "10m";
          max-file = "3";
        };
      };
    };

    # Rootless dockerd keeps its json-file logs under the apps user's home.
    logs.dockerFiles = ["${cfg.home}/.local/share/docker/containers/*/*-json.log"];

    # Fluxer's PostgreSQL and the bots want inotify/socket headroom.
    boot.kernel.sysctl = {
      "fs.inotify.max_user_instances" = 1024;
      "fs.inotify.max_user_watches" = 1048576;
    };

    # --- Secrets ----------------------------------------------------------------
    sops.secrets = lib.mapAttrs' (
      name: s:
        lib.nameValuePair name (
          {
            sopsFile = ../secrets + "/${name}";
            inherit (s) format;
            key = "";
            mode = "0400";
            group = "apps";
          }
          // (
            if s.containerUid == 0
            then {owner = "apps";}
            else {uid = cfg.subIdStart + s.containerUid - 1;}
          )
        )
    ) (lib.filterAttrs (name: _: haveSecret name) cfg.secrets);

    # --- Compose projects as user units -------------------------------------------
    # Only apps runs a rootless dockerd (not the admin user).
    systemd.user.services =
      {
        docker.unitConfig.ConditionUser = lib.mkForce "apps";

        # Rootless dockerd has a private /run in which /run/secrets is a copy of the
        # link as it was when dockerd started. After a deploy with changed secrets it
        # points at a removed directory and every container that mounts a secret fails
        # to start. Point it at the host's own link instead, which stays current.
        docker-secrets-link = {
          description = "let rootless dockerd follow /run/secrets";
          wantedBy = ["docker.service"];
          partOf = ["docker.service"];
          after = ["docker.service"];
          before = map (name: "compose-${name}.service") (lib.attrNames cfg.projects);
          unitConfig.ConditionUser = "apps";
          path = [pkgs.util-linux pkgs.coreutils];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            pid=$(cat "$XDG_RUNTIME_DIR/dockerd-rootless/child_pid")
            inside() { nsenter --target "$pid" --user --preserve-credentials --mount -- "$@"; }
            # .ro<number>/secrets.d: where rootlesskit shows the host's /run
            host=$(inside readlink /run/secrets.d)
            inside ln -sfn "''${host%.d}" /run/secrets
          '';
        };
      }
      // lib.mapAttrs' (
        name: p:
          lib.nameValuePair "compose-${name}" {
            description = "docker compose project ${p.projectName}";
            wantedBy = lib.optional cfg.live "default.target";
            after = ["docker.service"];
            requires = ["docker.service"];
            unitConfig = {
              ConditionUser = "apps";
              ConditionPathExists = [p.directory] ++ map secretPath p.secrets;
            };
            environment.DOCKER_HOST = "unix://%t/docker.sock";
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              WorkingDirectory = p.directory;
              ExecStart = "${composeCmd p} up --detach --remove-orphans";
              ExecStop = "${composeCmd p} stop";
              TimeoutStartSec = "20min";
              TimeoutStopSec = "5min";
            };
          }
      )
      cfg.projects;

    # Run compose for a project by hand: `appc fluxer ps`, `appc pluralkit logs -f`.
    environment.systemPackages = [
      (pkgs.writeShellScriptBin "appc" ''
        set -euo pipefail
        p="''${1:?usage: appc <project> <compose args...>}"; shift
        case "$p" in
        ${lib.concatStrings (
          lib.mapAttrsToList (name: pr: ''
            ${name}) exec sudo -u apps env XDG_RUNTIME_DIR=/run/user/${toString cfg.uid} DOCKER_HOST=unix:///run/user/${toString cfg.uid}/docker.sock bash -c 'cd "$0" && exec "$@"' ${lib.escapeShellArg pr.directory} ${composeCmd pr} "$@" ;;
          '')
          cfg.projects
        )}
        *) echo "unknown project $p (${lib.concatStringsSep " " (lib.attrNames cfg.projects)})" >&2; exit 1 ;;
        esac
      '')
      (pkgs.writeShellScriptBin "appsdocker" ''
        exec sudo -u apps env XDG_RUNTIME_DIR=/run/user/${toString cfg.uid} DOCKER_HOST=unix:///run/user/${toString cfg.uid}/docker.sock ${docker}/bin/docker "$@"
      '')
    ];

    # --- Firewall -------------------------------------------------------------------
    # Rootless Docker publishes ports from a user-space listener on the host, so the
    # host firewall applies (unlike rootful Docker).
    networking.nftables.enable = true;
  };
}
