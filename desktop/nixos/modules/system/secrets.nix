# sops-nix secrets for the system and for the user.
#
# Secrets live encrypted in <repo>/secrets/secrets.yaml (recipients: .sops.yaml).
# Until that file exists both halves stay inert, so the config builds without it.
#
#   System: decrypted at activation into /run/secrets/<name>, using the
#           machine key /var/lib/sops-nix/key.txt (generated on first boot).
#   User:   decrypted at login into ~/.config/sops-nix/secrets/<name>, using
#           your key ~/.config/sops/age/keys.txt.
#
# Declare a secret wherever it's used, e.g. in a feature file:
#   flake.modules.nixos.base.sops.secrets."wifi/home" = { };
#   flake.modules.homeManager.dev.sops.secrets.github-token = { };
{
  inputs,
  config,
  ...
}: let
  inherit (config.my) username;
  secretsFile = ../../secrets/secrets.yaml;
  haveSecrets = builtins.pathExists secretsFile;
  # Whole-file secret: one line, `access-tokens = github.com=<token>`. Lets Nix fetch
  # the private `site` input. Inert until the file exists (create it with
  # `sops secrets/nix-access-tokens`).
  tokensFile = ../../secrets/nix-access-tokens;
  haveTokens = builtins.pathExists tokensFile;
in {
  flake.modules.nixos.base = {
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [inputs.sops-nix.nixosModules.sops];

    sops = lib.mkMerge [
      (lib.mkIf haveSecrets {
        defaultSopsFile = secretsFile;
        age = {
          keyFile = "/var/lib/sops-nix/key.txt";
          generateKey = true;
        };
        # Hashed (mkpasswd -m yescrypt) login password for the primary user.
        secrets."${username}-password".neededForUsers = true;
      })
      # Root and wheel (your user) can read it, so `nix` and `nixos-rebuild` both
      # get the token.
      (lib.mkIf haveTokens {
        secrets.nix-access-tokens = {
          sopsFile = tokensFile;
          format = "binary";
          group = "wheel";
          mode = "0440";
        };
      })
    ];

    # `!include` skips the file when it's missing.

    nix.extraOptions = lib.mkIf haveTokens "!include ${config.sops.secrets.nix-access-tokens.path}";

    users.users.${username}.hashedPasswordFile = lib.mkIf haveSecrets config.sops.secrets."${username}-password".path;

    environment.systemPackages = with pkgs; [
      sops
      age
      ssh-to-age
    ];
  };

  flake.modules.homeManager.base = {
    config,
    lib,
    ...
  }: {
    imports = [inputs.sops-nix.homeManagerModules.sops];

    sops = lib.mkIf haveSecrets {
      defaultSopsFile = secretsFile;
      age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
    };
  };
}
