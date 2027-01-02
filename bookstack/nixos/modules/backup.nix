# Hourly backup of the wiki to Backblaze B2 with restic (encrypted here, only changes
# are uploaded). The standby server fetches its copy of the wiki from it.
#
#   s3://<bookstack-backup-bucket>/bookstack   a restic repository with
#     /var/backup/mysql/bookstack.gz   a dump of the database, made right before
#     /var/lib/bookstack               images, attachments and themes; without what
#                                      BookStack rebuilds by itself
#
# APP_KEY is not in it: secrets/bookstack-app-key. Some database fields need it.
#
# Credentials: secrets/backup.env, written by ../../../scripts/backup-secret.sh bookstack:
#   AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY   B2 key for that bucket only
#   RESTIC_PASSWORD                            without it the backup cannot be read
# `restic-bookstack <command>` on the host (as root) runs restic with these settings.
# Restore: ../README.md.
{
  config,
  lib,
  pkgs,
  site,
  ...
}: let
  data = "/var/lib/bookstack";
  dumps = config.services.mysqlBackup.location;
in {
  services.restic.backups.bookstack = {
    repository = "s3:https://s3.us-east-005.backblazeb2.com/${site.names.bookstackBackupBucket}/bookstack";
    environmentFile = "/var/lib/secrets/backup.env";
    initialize = true;
    backupPrepareCommand = ''
      #!${pkgs.runtimeShell}
      # Waits for the dump; a failed dump fails the backup.
      exec ${config.systemd.package}/bin/systemctl start mysql-backup.service
    '';
    paths = [data dumps];
    exclude = [
      "${data}/cache"
      "${data}/storage/framework"
      "${data}/storage/logs"
    ];
    pruneOpts = ["--keep-hourly 24" "--keep-daily 5" "--keep-weekly 3" "--keep-monthly 2"];
    runCheck = true;
    timerConfig = {
      OnCalendar = "hourly";
      RandomizedDelaySec = "5m";
      Persistent = true;
    };
  };

  services.mysqlBackup = {
    enable = true;
    databases = ["bookstack"];
    singleTransaction = true; # the wiki keeps working meanwhile
  };
  # The backup starts the dump, so it needs no timer of its own.
  systemd.timers.mysql-backup.enable = lib.mkForce false;
}
