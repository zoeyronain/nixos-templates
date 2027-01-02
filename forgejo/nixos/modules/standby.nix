# Forgejo can move to the rented standby server for a while. `app-lock` keeps it off here
# meanwhile, see ../../../common/modules/app-lock.nix.
{site, ...}: {
  imports = [../../../common/modules/app-lock.nix];

  appLock = {
    name = "git.${site.domain.lab}";
    units = [
      "forgejo.service"
      "forgejo-runner-token.service"
      "forgejo-runner-local.service"
      "restic-backups-forgejo.timer"
    ];
  };
}
