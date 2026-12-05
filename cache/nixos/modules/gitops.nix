# GitOps for this host (the same file in every template):
#
# - comin follows the public nixos-templates repo (main branch) and switches to
#   nixosConfigurations.<hostName> from <hostName>/nixos whenever it changes.
# - sops-nix decrypts ../secrets/* with this host's age key. By default every
#   file there is a whole-file (binary) secret, linked to /var/lib/secrets/<file>,
#   the path the service modules read. Create/refresh them with
#   ../../scripts/pull-secrets.sh; recipients are in ../.sops.yaml.
# - ../secrets/nix-access-tokens (if present) lets Nix fetch the private `site`
#   input (LAN addresses and domains), for comin's builds on this host.
# - Rollouts are staggered so the hosts don't all build at once on pve: each host
#   polls on its own period (gitops.pollPeriod, 5-25 min from a hash of its name),
#   and nix-daemon builds at idle CPU/IO priority, one derivation at a time.
{
  config,
  lib,
  username,
  ...
}:
let
  cfg = config.gitops;
  secretsDir = ../secrets;
  present =
    if builtins.pathExists secretsDir then
      builtins.attrNames (lib.filterAttrs (_: type: type == "regular") (builtins.readDir secretsDir))
    else
      [ ];
  tokenFile = "nix-access-tokens";
  # 300-1500 s, stable per host name.
  hashedPeriod =
    300
    + lib.mod (lib.fromHexString (
      builtins.substring 0 8 (builtins.hashString "sha256" config.networking.hostName)
    )) 1201;
in
{
  options.gitops = {
    pollPeriod = lib.mkOption {
      type = lib.types.ints.positive;
      default = hashedPeriod;
      defaultText = lib.literalExpression "300-1500, from a hash of networking.hostName";
      description = ''
        Seconds between comin's polls of the repository. Different on every host so
        a push to main is picked up (and built) at different times, not all at once.
      '';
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
      description = "Files in ../secrets handled here as whole-file secrets.";
    };
    secretOptions = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = { };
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
      default = { };
      example = {
        "vaultwarden.env" = [ "vaultwarden.service" ];
      };
      description = "Units to restart when a given secret changes.";
    };
  };

  config = {
    users.users.${username}.openssh.authorizedKeys.keys = [ cfg.deployKey ];

    services.comin = {
      enable = true;
      remotes = [
        {
          name = "origin";
          url = cfg.repository;
          branches.main.name = "main";
          poller.period = cfg.pollPeriod;
        }
      ];
      repositorySubdir = "${config.networking.hostName}/nixos";
    };

    sops = {
      # The host's own age key (Vaultwarden: nixos-age/<hostName>), put there by
      # scripts/install-vm.sh / install-lxc.sh / deploy.sh. sops-nix fails every
      # secret while it is missing, so it must exist before this config is first
      # activated.
      age.keyFile = "/var/lib/sops-nix/key.txt";
      age.sshKeyPaths = [ ];
      gnupg.sshKeyPaths = [ ];
      secrets = lib.genAttrs (builtins.filter (f: builtins.elem f present) cfg.binarySecrets) (
        f:
        {
          sopsFile = secretsDir + "/${f}";
          format = "binary";
          restartUnits = cfg.restartUnits.${f} or [ ];
        }
        // lib.optionalAttrs (f != tokenFile) { path = "/var/lib/secrets/${f}"; }
        // lib.optionalAttrs (f == tokenFile) { restartUnits = [ "nix-daemon.service" ]; }
        // (cfg.secretOptions.${f} or { })
      );
    };

    # comin's builds yield to the services (LXCs share pve's kernel, so this holds
    # across containers too). Deploys from scripts/deploy.sh build elsewhere.
    nix.daemonCPUSchedPolicy = lib.mkDefault "idle";
    nix.daemonIOSchedClass = lib.mkDefault "idle";
    nix.settings.max-jobs = lib.mkDefault 1;

    # `!include` skips a missing file, so the first deploy works before the
    # secret exists; after that the daemon (and comin) can fetch `site`.
    nix.extraOptions = lib.mkIf (builtins.elem tokenFile present) ''
      !include ${config.sops.secrets.${tokenFile}.path}
    '';
  };
}
