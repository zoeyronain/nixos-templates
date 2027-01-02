# The vault can move to the rented standby server for a while. `app-lock` keeps it off here
# meanwhile, see ../../../common/modules/app-lock.nix.
{
  pkgs,
  site,
  ...
}: {
  imports = [../../../common/modules/app-lock.nix];

  appLock = {
    name = "vault.${site.domain.id}";
    units = [
      "vaultwarden.service"
      "backup-vaultwarden.timer"
      "restic-backups-vaultwarden.timer"
    ];
  };

  # scripts/switch.sh checks the database with it on the way back.
  environment.systemPackages = [pkgs.sqlite];
}
