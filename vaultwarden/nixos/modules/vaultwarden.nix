# Vaultwarden using the NixOS module (replaces the community-script install in
# /opt/vaultwarden on CT 103).
#
# Listens on plain HTTP 0.0.0.0:8000; TLS terminates on the edge proxy
# (edge/nixos/nginx/conf.d/vault.<id-domain>.conf -> http://<vaultwarden-ip>:8000).
#
# Secrets: the old /opt/vaultwarden/.env lives at /var/lib/secrets/vaultwarden.env
# (root:root 0600, never in the Nix store), minus the keys set here
# (ROCKET_TLS/ADDRESS/PORT, DATA_FOLDER, WEB_VAULT_*); see
# scripts/migrate-vaultwarden.sh. It is loaded after the generated env file,
# so it wins for anything else it sets (ADMIN_TOKEN, SMTP_*, ...).
#
# Data: /opt/vaultwarden/data (db.sqlite3, rsa_key.pem, config.json,
# icon_cache) goes to /var/lib/vaultwarden, owned by vaultwarden:vaultwarden.
# Note config.json (admin-panel settings) overrides env vars for its keys.
{site, ...}: let
  secrets = "/var/lib/secrets/vaultwarden.env";
  port = 8000;
in {
  services.vaultwarden = {
    enable = true;
    dbBackend = "sqlite";

    config = {
      DOMAIN = "https://vault.${site.domain.id}";
      ROCKET_ADDRESS = "0.0.0.0";
      ROCKET_PORT = port;
      SIGNUPS_ALLOWED = false;
    };

    environmentFile = secrets;

    # Nightly sqlite + key/attachment backup (backup-vaultwarden.timer, 23:00).
    backupDir = "/var/backup/vaultwarden";
  };

  systemd.services.vaultwarden.unitConfig.ConditionPathExists = secrets;

  systemd.tmpfiles.rules = [
    "d /var/lib/secrets 0700 root root -"
  ];

  # Reverse-proxied by the edge; reachable from the LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [port];
    }
  ];
}
