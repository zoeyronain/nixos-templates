# Hourly backup to Backblaze B2 with restic (encrypted here, only changes are uploaded).
# The standby server fetches its copy of Forgejo from it.
#
#   s3://<forgejo-backup-bucket>/forgejo   a restic repository with
#     /var/backup/postgresql   a dump of the database, made right before
#     /var/lib/forgejo         repositories, LFS, packages, attachments and the keys in
#                              custom/conf; without what Forgejo rebuilds by itself
#
# Forgejo keeps running: the dump comes first, so files can only be newer than it.
#
# Credentials: secrets/backup.env, written by ../scripts/backup-secret.sh:
#   AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY   B2 key for that bucket only
#   RESTIC_PASSWORD                            without it the backup cannot be read
# `restic-forgejo <command>` on the host (as root) runs restic with these settings.
# Restore: ../README.md.
{
  config,
  pkgs,
  site,
  ...
}: let
  data = config.services.forgejo.stateDir;
  dump = config.services.postgresqlBackup.location;
in {
  services.restic.backups.forgejo = {
    repository = "s3:https://s3.us-east-005.backblazeb2.com/${site.names.forgejoBackupBucket}/forgejo";
    environmentFile = "/var/lib/secrets/backup.env";
    initialize = true;
    backupPrepareCommand = ''
      #!${pkgs.runtimeShell}
      # Waits for the dump; a failed dump fails the backup.
      exec ${config.systemd.package}/bin/systemctl start postgresqlBackup-${config.services.forgejo.database.name}.service
    '';
    paths = [data dump];
    exclude = map (d: "${data}/${d}") [
      "data/indexers"
      "data/queues"
      "data/repo-archive"
      "data/tmp"
      "log"
    ];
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

  # Left from before the dumps were gzip files.
  systemd.tmpfiles.rules = ["r ${dump}/forgejo.sql.zstd"];

  # The backup starts the dump, so it needs no timer of its own.
  services.postgresqlBackup.startAt = [];
}
