# Hourly backup of the vault to Backblaze B2 with restic (encrypted here, only changes
# are uploaded). The standby server fetches its copy of the vault from it.
#
#   s3://<vaultwarden-backup-bucket>/vaultwarden   a restic repository with
#     /var/lib/vaultwarden-offsite/db.sqlite3   a checked copy of the database, made
#                                               right before
#     /var/lib/vaultwarden                      rsa_key.pem, attachments, sends; without
#                              the running database, the icon cache and config.json
#                              (admin panel settings with the mail login: the standby can
#                              read this repository and must not send mail)
#
# Credentials: secrets/backup.env, written by ../scripts/backup-secret.sh:
#   AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY   B2 key for that bucket only
#   RESTIC_PASSWORD                            without it the backup cannot be read
# `restic-vaultwarden <command>` on the host (as root) runs restic with these settings.
# Restore: ../README.md.
{
  lib,
  pkgs,
  site,
  ...
}: let
  data = "/var/lib/vaultwarden";
  copy = "/var/lib/vaultwarden-offsite";
in {
  services.restic.backups.vaultwarden = {
    repository = "s3:https://s3.us-east-005.backblazeb2.com/${site.names.vaultwardenBackupBucket}/vaultwarden";
    environmentFile = "/var/lib/secrets/backup.env";
    initialize = true;
    backupPrepareCommand = ''
      #!${pkgs.runtimeShell}
      set -eu
      # As the service's user: root would leave files next to the database that the
      # running server cannot write.
      ${pkgs.util-linux}/bin/runuser -u vaultwarden -- ${lib.getExe pkgs.sqlite} \
        ${data}/db.sqlite3 ".timeout 30000" ".backup '${copy}/new.sqlite3'"
      test "$(${lib.getExe pkgs.sqlite} ${copy}/new.sqlite3 'PRAGMA integrity_check')" = ok
      mv -f ${copy}/new.sqlite3 ${copy}/db.sqlite3
    '';
    paths = [data copy];
    exclude = [
      "${data}/db.sqlite3*"
      "${data}/config.json"
      "${data}/icon_cache"
      "${data}/tmp"
      "${copy}/new.sqlite3*"
    ];
    pruneOpts = ["--keep-hourly 24" "--keep-daily 5" "--keep-weekly 3" "--keep-monthly 2"];
    runCheck = true;
    timerConfig = {
      OnCalendar = "hourly";
      RandomizedDelaySec = "5m";
      Persistent = true;
    };
  };

  systemd.tmpfiles.rules = ["d ${copy} 0700 vaultwarden vaultwarden -"];
}
