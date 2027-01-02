# authentik can move to the rented standby server for a while. `app-lock` keeps it off here
# meanwhile, see ../../../common/modules/app-lock.nix.
{site, ...}: {
  imports = [../../../common/modules/app-lock.nix];

  appLock = {
    name = "auth.${site.domain.id}";
    units = [
      "podman-authentik-server.service"
      "podman-authentik-worker.service"
      "podman-authentik-ldap.service"
      "restic-backups-authentik.timer"
    ];
  };
}
