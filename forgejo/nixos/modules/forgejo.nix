# Forgejo on :3000, behind edge (https://git.<lab-domain>).
#
# State:
#   PostgreSQL database `forgejo`   accounts, issues, settings (dumped to
#                                   /var/backup/postgresql by backup.nix)
#   /var/lib/forgejo                repositories, LFS, packages, avatars, and the keys
#                                   the module generates in custom/conf (a restore
#                                   needs those together with the database)
{
  config,
  lib,
  pkgs,
  site,
  ...
}: let
  cfg = config.services.forgejo;
  host = "git.${site.domain.lab}";
  sshPort = 2222;
in {
  services.forgejo = {
    enable = true;
    package = pkgs.callPackage ../pkgs/forgejo.nix {};
    database.type = "postgres"; # local, over the socket
    lfs.enable = true;
    settings = {
      server = {
        DOMAIN = host;
        ROOT_URL = "https://${host}/";
        HTTP_PORT = 3000;
        # Git over SSH by Forgejo's own server, apart from the host's sshd, and from the
        # LAN only. Addresses show port 22: the clients' SSH config maps the name to
        # this host and port (desktop/nixos/modules/dev/forgejo-ssh.nix).
        DISABLE_SSH = false;
        START_SSH_SERVER = true;
        SSH_USER = "git";
        BUILTIN_SSH_SERVER_USER = "git";
        SSH_LISTEN_PORT = sshPort;
        SSH_PORT = 22;
        OFFLINE_MODE = true; # no avatars or scripts from other sites
      };
      # One person's server: accounts are made with `forgejo-admin`.
      service = {
        DISABLE_REGISTRATION = true;
        DEFAULT_KEEP_EMAIL_PRIVATE = true;
      };
      openid = {
        ENABLE_OPENID_SIGNIN = false;
        ENABLE_OPENID_SIGNUP = false;
      };
      repository = {
        DEFAULT_PRIVATE = "private";
        ENABLE_PUSH_CREATE_USER = true;
      };
      session.COOKIE_SECURE = true;
      security = {
        # The client's address comes from the edge.
        REVERSE_PROXY_LIMIT = 1;
        REVERSE_PROXY_TRUSTED_PROXIES = "127.0.0.0/8,${site.ip.edge}/32";
      };
      log.LEVEL = "Info";
      "cron.update_checker".ENABLED = false;
    };
  };

  # The fork reads custom emoji from here and logs an error at every start without it.
  systemd.tmpfiles.rules = map (d: "d ${cfg.customDir}/${d} 0750 ${cfg.user} ${cfg.group} - -") [
    "public"
    "public/assets"
    "public/assets/img"
    "public/assets/img/emoji"
  ];

  # Forgejo's admin commands with the service's user and paths, e.g.
  #   forgejo-admin user create --admin --username <name> --email <address> --random-password
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "forgejo-admin" ''
      cd ${cfg.stateDir} 2>/dev/null || cd /
      exec sudo -u ${cfg.user} env \
        HOME=${cfg.stateDir} \
        FORGEJO_WORK_DIR=${cfg.stateDir} \
        FORGEJO_CUSTOM=${cfg.customDir} \
        ${lib.getExe cfg.package} admin "$@"
    '')
  ];

  services.postgresqlBackup = {
    enable = true;
    databases = [cfg.database.name];
    location = "/var/backup/postgresql";
    compression = "gzip"; # the standby server's images have no zstd
  };

  # The web side is for the edge only, Git over SSH for the LAN only.
  firewall.allowFrom = [
    {
      source = site.ip.edge;
      tcp = [3000];
    }
    {
      source = site.lan.cidr;
      tcp = [sshPort];
    }
  ];
}
