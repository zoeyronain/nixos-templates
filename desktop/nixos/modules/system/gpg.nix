# GnuPG: the `gpg` command and its agent, with a Qt window for passphrases.
# Keys stay in ~/.gnupg, outside this repo. SSH keys are not handled by this agent.
# Git signs every commit and tag with the key named in the private site repo.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
in {
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    programs.gpg.enable = true;
    services.gpg-agent = {
      enable = true;
      pinentry.package = pkgs.pinentry-qt;
    };

    programs.git.signing = {
      key = site.git.gpgFingerprint;
      format = "openpgp";
      signByDefault = true;
    };
  };
}
