# BookOrbit book library on :3000, behind edge (https://read.<lab-domain>).
#
# State:
#   PostgreSQL database `bookorbit`   accounts, library settings, metadata
#   /var/lib/bookorbit                covers and other app data, book-bucket/
#   /books                            the library: pve's /mnt/10tb/books (bind mount,
#                                     see ../hosts/bookorbit/hardware-configuration.nix)
# secrets/bookorbit.env holds JWT_SECRET and SETUP_BOOTSTRAP_TOKEN, carried over
# from the Debian CT 175 so existing sessions stay valid.
{
  lib,
  site,
  ...
}: let
  url = "https://read.${site.domain.lab}";
in {
  services.bookorbit = {
    enable = true;
    environment = {
      NODE_ENV = "production";
      APP_URL = url;
      CLIENT_URL = url;
      BOOK_DOCK_PATH = "/var/lib/bookorbit/book-bucket";
      NODE_OPTIONS = "--max-old-space-size=2048";
    };
    environmentFile = "/var/lib/secrets/bookorbit.env";
  };

  # The books belong to pve's gid 1000, mapped 1:1 into this CT. Uploads stay
  # group-writable so they can still be managed from the NAS side.
  users.groups.books.gid = 1000;
  users.users.bookorbit.extraGroups = ["books"];
  systemd.services.bookorbit = {
    serviceConfig.UMask = lib.mkForce "0002";
    # Without the bind mount BookOrbit would see an empty library.
    unitConfig.ConditionPathIsMountPoint = "/books";
  };

  gitops.restartUnits."bookorbit.env" = ["bookorbit.service"];

  # Reverse-proxied by the edge; reachable from the LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [3000];
    }
  ];
}
