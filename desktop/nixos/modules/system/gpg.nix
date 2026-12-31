# GnuPG: the `gpg` command and its agent, with a Qt window for passphrases.
# Keys stay in ~/.gnupg, outside this repo. SSH keys are not handled by this agent.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    programs.gpg.enable = true;
    services.gpg-agent = {
      enable = true;
      pinentry.package = pkgs.pinentry-qt;
    };
  };
}
