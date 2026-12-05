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
in
{
  options.gitops = {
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

    # `!include` skips a missing file, so the first deploy works before the
    # secret exists; after that the daemon (and comin) can fetch `site`.
    nix.extraOptions = lib.mkIf (builtins.elem tokenFile present) ''
      !include ${config.sops.secrets.${tokenFile}.path}
    '';
  };
}
