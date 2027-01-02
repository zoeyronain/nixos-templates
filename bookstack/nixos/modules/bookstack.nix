# BookStack for wiki.<lab-domain>: the upstream services.bookstack module (PHP-FPM +
# nginx on port 80) with a local MariaDB. TLS ends on the edge (CT 802), which
# proxies wiki.<lab-domain> to <bookstack-ip>:80.
#
# State, all under /var/lib (carried over from CT 125, Debian + Apache, v26.09.2):
#   /var/lib/mysql                       database `bookstack` (socket auth, no password)
#   /var/lib/bookstack/public/uploads    images
#   /var/lib/bookstack/storage/uploads   attachments
#   /var/lib/secrets/bookstack-app-key   APP_KEY (sops: secrets/bookstack-app-key). It
#                                        encrypts some database fields (MFA secrets), so
#                                        it must stay the one CT 125 used.
#
# bookstack-setup runs `artisan migrate` before PHP-FPM starts, so a version bump
# here upgrades the database on the next deploy.
{
  config,
  lib,
  pkgs,
  site,
  ...
}: let
  # nixpkgs 26.11 has 25.12.3, older than the database (CT 125 ran v26.09.2), so pin
  # it. v26.12.1 is the current release. To update: bump `version`, set both hashes to
  # pkgs.lib.fakeHash, build, and copy the hashes nix reports.
  version = "26.12.1";
  bookstack = pkgs.bookstack.overrideAttrs (_old: {
    inherit version;
    src = pkgs.fetchFromGitHub {
      owner = "bookstackapp";
      repo = "bookstack";
      tag = "v${version}";
      hash = "sha256-H/KuZ8wqrvrtdHprCHTj+PP1QhaXJInXBLBeFoTRoPg=";
    };
    vendorHash = "sha256-6e76zkmAlSsk0w8PqUNorFUeXsjCu0Q4XPEDKDrTdTI=";
  });
  hostname = "wiki.${site.domain.lab}";
in {
  services.bookstack = {
    enable = true;
    package = bookstack;
    inherit hostname;
    # The edge sends Host: <bookstack-ip>, so answer any name here.
    nginx = {
      default = true;
      listen = [
        {
          addr = "0.0.0.0";
          port = 80;
        }
      ];
    };
    maxUploadSize = "100M";
    settings = {
      APP_URL = "https://${hostname}";
      APP_KEY_FILE = "/var/lib/secrets/bookstack-app-key"; # where common/modules/gitops.nix puts it
      # Client addresses in logs and audit entries come from the edge's X-Forwarded-For.
      APP_PROXIES = lib.concatStringsSep "," ([site.ip.edge] ++ lib.optional (site.ip ? edge-next) site.ip.edge-next);
      DB_HOST = "localhost";
      DB_SOCKET = "/run/mysqld/mysqld.sock";
      DB_DATABASE = "bookstack";
      DB_USERNAME = "bookstack";
      # Errors go to /var/lib/bookstack/storage/logs/laravel.log (the default). Not
      # "stderr": PHP-FPM workers' stderr is discarded, which hides every error.
    };
  };

  # Read by bookstack-setup and PHP-FPM, both running as `bookstack`. The module's
  # group is `nginx` when it has an nginx vhost (no `bookstack` group exists then),
  # and an unknown group makes sops-install-secrets skip every secret.
  gitops.secretOptions."bookstack-app-key" = {
    owner = config.services.bookstack.user;
    group = config.services.bookstack.group;
    mode = "0400";
    # bookstack-setup caches the config (with the key): rebuild it, then restart FPM.
    restartUnits = [
      "bookstack-setup.service"
      "phpfpm-bookstack.service"
    ];
  };

  services.mysql = {
    enable = true;
    package = pkgs.mariadb;
    settings.mysqld = {
      character-set-server = "utf8mb4";
      collation-server = "utf8mb4_unicode_ci";
    };
    ensureDatabases = ["bookstack"];
    ensureUsers = [
      {
        name = "bookstack";
        ensurePermissions."bookstack.*" = "ALL PRIVILEGES";
      }
    ];
  };

  # Nightly dump, kept for the Proxmox backup of this CT to pick up.
  services.mysqlBackup = {
    enable = true;
    databases = ["bookstack"];
    calendar = "03:15:00";
  };

  # Reverse-proxied by the edge; reachable from the LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [80];
    }
  ];
}
