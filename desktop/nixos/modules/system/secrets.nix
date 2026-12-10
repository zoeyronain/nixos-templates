# sops-nix secrets for the system and for the user.
#
# Secrets live encrypted in <repo>/secrets/secrets.yaml (recipients: .sops.yaml).
# Until that file exists both halves stay inert, so the config builds without it.
#
#   System: decrypted at activation into /run/secrets/<name>, using the
#           machine key /var/lib/sops-nix/key.txt (copied in at install from
#           Vaultwarden nixos-age/desktop; never generated, see below).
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
  # Whole-file secret holding ONLY the GitHub token (no `access-tokens =` and no
  # `github.com=`): the config builds that line itself, so it can't be mangled while
  # editing. Lets Nix fetch the private `site` input. Inert until the file exists
  # (create it with `sops secrets/github-token`).
  tokensFile = ../../secrets/github-token;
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
          # No generateKey: a freshly generated key is not a recipient in .sops.yaml,
          # so it can never decrypt anything, and it hid the missing real key (fresh
          # install, 2026-12-10). Without it a missing key fails loudly at activation.
          generateKey = false;
        };
        # Hashed (mkpasswd -m yescrypt) login password for the primary user.
        secrets."${username}-password".neededForUsers = true;
      })
      (lib.mkIf haveTokens {
        secrets.github-token = {
          sopsFile = tokensFile;
          format = "binary";
        };
        # Rendered at activation from the token. Root and wheel (your user) can read
        # it, so `nix` and `nixos-rebuild` both get the token.
        templates."nix-access-tokens" = {
          content = "access-tokens = github.com=${config.sops.placeholder.github-token}\n";
          group = "wheel";
          mode = "0440";
        };
      })
    ];

    nix.extraOptions = lib.mkIf haveTokens "!include ${config.sops.templates."nix-access-tokens".path}";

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
