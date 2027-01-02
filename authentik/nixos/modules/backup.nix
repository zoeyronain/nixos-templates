# Hourly backup to Backblaze B2 with restic (encrypted here, only changes are uploaded).
# The standby server fetches its copy of authentik from it.
#
#   s3://<authentik-backup-bucket>/authentik   a restic repository with
#     /var/backup/postgresql   a dump of the database, made right before: nearly everything
#     /var/lib/authentik       uploads, certificates and templates (empty so far)
#
# AUTHENTIK_SECRET_KEY and the LDAP outpost's token are not in it: secrets/authentik.env and
# secrets/authentik-ldap.env. Without the same secret key every login session ends.
#
# Credentials: secrets/backup.env, written by ../../../scripts/backup-secret.sh authentik:
#   AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY   B2 key for that bucket only
#   RESTIC_PASSWORD                            without it the backup cannot be read
# `restic-authentik <command>` on the host (as root) runs restic with these settings.
# Restore: ../README.md.
{
  config,
  pkgs,
  site,
  ...
}: let
  dump = config.services.postgresqlBackup.location;
in {
  services.restic.backups.authentik = {
    repository = "s3:https://s3.us-east-005.backblazeb2.com/${site.names.authentikBackupBucket}/authentik";
    environmentFile = "/var/lib/secrets/backup.env";
    initialize = true;
    backupPrepareCommand = ''
      #!${pkgs.runtimeShell}
      # Waits for the dump; a failed dump fails the backup.
      exec ${config.systemd.package}/bin/systemctl start postgresqlBackup-authentik.service
    '';
    paths = ["/var/lib/authentik" dump];
    pruneOpts = ["--keep-hourly 24" "--keep-daily 5" "--keep-weekly 3" "--keep-monthly 2"];
    # Also reads back a part of the stored data, a different one each time.
    runCheck = true;
    checkOpts = ["--read-data-subset=5%"];
    timerConfig = {
      OnCalendar = "hourly";
      RandomizedDelaySec = "5m";
      Persistent = true;
    };
  };

  services.postgresqlBackup = {
    enable = true;
    databases = ["authentik"];
    location = "/var/backup/postgresql";
    # gzip, because the standby's images have no zstd.
    compression = "gzip";
    # The backup starts the dump, so it needs no timer of its own.
    startAt = [];
  };

  systemd.tmpfiles.rules = [
    # Made by hand at the move with 0700 for root, so the dump (user postgres) never got in.
    # 0711: passing through is enough; nobody else can list it.
    "d /var/backup 0711 root root -"
    "z /var/backup/*.dump 0600 root root -"
    # Left from before the dumps were gzip files.
    "r ${dump}/authentik.sql.zstd"
  ];
}
