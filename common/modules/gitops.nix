# GitOps for a host, imported by every server template's flake.nix. Each one sets
# gitops.secretsDir to its own secrets folder:
#
# - comin follows the public nixos-templates repo (main branch) and switches to
#   nixosConfigurations.<hostName> from <hostName>/nixos whenever it changes.
# - sops-nix decrypts <name>/nixos/secrets/* with this host's age key. By default every
#   file there is a whole-file (binary) secret, linked to /var/lib/secrets/<file>,
#   the path the service modules read. Create/refresh them with
#   scripts/pull-secrets.sh; recipients are in <name>/nixos/.sops.yaml.
# - secrets/nix-access-tokens (if present) lets Nix fetch the private `site`
#   input (LAN addresses and domains), for comin's builds on this host.
# - Hosts don't build their own systems: comin follows the `built` branch, which
#   scripts/cache-build.sh on the admin machine moves only after it has built every
#   host's system for that commit and put it in the LAN cache (cache/nixos).
#   The cache is a substituter here, so comin downloads. If it misses or is down,
#   nix-daemon builds at idle CPU/IO priority, one derivation at a time.
{
  config,
  lib,
  site,
  username,
  ...
}: let
  cfg = config.gitops;
  inherit (cfg) secretsDir;
  present =
    if builtins.pathExists secretsDir
    then builtins.attrNames (lib.filterAttrs (_: type: type == "regular") (builtins.readDir secretsDir))
    else [];
  tokenFile = "nix-access-tokens";
in {
  options.gitops = {
    secretsDir = lib.mkOption {
      type = lib.types.path;
      example = lib.literalExpression "./secrets";
      description = "This host's folder of sops-encrypted files (may be missing).";
    };
    branch = lib.mkOption {
      type = lib.types.str;
      default = "built";
      description = ''
        Branch comin deploys. `built` trails main: scripts/cache-build.sh moves it once a
        commit's systems are all in the LAN cache. "main" deploys without waiting (and
        builds here).
      '';
    };
    cache = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "http://${site.ip.cache}:5000";
      description = "LAN binary cache (harmonia, CT 821); null to not use it.";
    };
    cachePublicKey = lib.mkOption {
      type = lib.types.str;
      # Private half: cache/nixos/secrets/cache-signing-key.
      default = "nixos-cache-1:n/vz91eMBwz2kdpuNcu+o7i6dpS+mg/9mqXQn6PyucI=";
      description = "Key the LAN cache signs with.";
    };

    repository = lib.mkOption {
      type = lib.types.str;
      default = "https://github.com/zoeyronain/nixos-templates.git";
      description = "Public repository comin deploys from.";
    };
    deployKey = lib.mkOption {
      type = lib.types.str;
      # ~/.ssh/nixos-deploy on the admin machine (private key also in Vaultwarden:
      # nixos-deploy/ssh). Used only by scripts/ and the installer ISO.
      default = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILmnnwMAdwBPcdWUbn35JcEFy2tJkHD7XdYkdCBkwAzg nixos-deploy";
      description = "SSH key the deployment scripts log in with (as the admin user, which has passwordless sudo).";
    };
    binarySecrets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = present;
      description = "Files in secretsDir handled here as whole-file secrets.";
    };
    secretOptions = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = {};
      example = {
        "tls.key" = {
          path = "/etc/nginx/tls.key";
          group = "nginx";
          mode = "0440";
        };
      };
      description = "Extra sops.secrets settings per file (path, owner, group, mode, ...).";
    };
    restartUnits = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = {};
      example = {
        "vaultwarden.env" = ["vaultwarden.service"];
      };
      description = "Units to restart when a given secret changes.";
    };
  };

  config = {
    users.users.${username}.openssh.authorizedKeys.keys = [cfg.deployKey];

    services.comin = {
      enable = true;
      remotes = [
        {
          name = "origin";
          url = cfg.repository;
          branches.main.name = cfg.branch;
        }
      ];
      repositorySubdir = "${config.networking.hostName}/nixos";
    };

    # comin's metrics (did the last evaluation, build and switch work?), for the alerts in
    # monitoring/nixos/modules/host-update-alerts.yml.
    firewall.allowFrom = [
      {
        source = site.ip.monitoring;
        tcp = [config.services.comin.exporter.port];
      }
    ];

    sops = {
      # The host's own age key (Vaultwarden: nixos-age/<hostName>), put there by
      # scripts/install-vm.sh / install-lxc.sh / deploy.sh. sops-nix fails every
      # secret while it is missing, so it must exist before this config is first
      # activated.
      age.keyFile = "/var/lib/sops-nix/key.txt";
      age.sshKeyPaths = [];
      gnupg.sshKeyPaths = [];
      secrets = lib.genAttrs (builtins.filter (f: builtins.elem f present) cfg.binarySecrets) (
        f:
          {
            sopsFile = secretsDir + "/${f}";
            format = "binary";
            restartUnits = cfg.restartUnits.${f} or [];
          }
          // lib.optionalAttrs (f != tokenFile) {path = "/var/lib/secrets/${f}";}
          // lib.optionalAttrs (f == tokenFile) {restartUnits = ["nix-daemon.service"];}
          // (cfg.secretOptions.${f} or {})
      );
    };

    nix.settings = lib.mkMerge [
      (lib.mkIf (cfg.cache != null) {
        substituters = [cfg.cache];
        trusted-public-keys = [cfg.cachePublicKey];
        # A cache that is off or unreachable costs seconds, not a failed deploy: nix
        # then builds what it cannot download.
        connect-timeout = 5;
        fallback = true;
      })
      # Builds that still happen here: one derivation at a time...
      {max-jobs = lib.mkDefault 1;}
    ];
    # ...at idle priority, so they yield to the services (LXCs share pve's kernel, so
    # this holds across containers). Deploys from scripts/deploy.sh build elsewhere.
    nix.daemonCPUSchedPolicy = lib.mkDefault "idle";
    nix.daemonIOSchedClass = lib.mkDefault "idle";

    # `!include` skips a missing file, so the first deploy works before the
    # secret exists; after that the daemon (and comin) can fetch `site`.
    nix.extraOptions = lib.mkIf (builtins.elem tokenFile present) ''
      !include ${config.sops.secrets.${tokenFile}.path}
    '';
  };
}
