# Nightly backups to Backblaze B2 (the S3 account Fluxer's uploads already use),
# encrypted with age before they leave the machine (Fluxer backups hold every
# password and key, and the docs say they are not encrypted).
#
#   s3://${bucket}/fluxer/<UTC stamp>/
#     fluxer-db.pgdump.age        pg_dump -Fc of Fluxer's own PostgreSQL
#     fluxer.tar.zst.age          fluxerd backup: search index, settings, keys (uploads
#                                 are already in B2, so not included). Fluxer is
#                                 paused until the archive is written, so it goes to the
#                                 disk first: straight to B2 that took minutes.
#     pluralkit.pgdump.age        pg_dump -Fc
#     bifrost.pgdump.age          pg_dump -Fc
#     fluxy-mongo.archive.gz.age  mongodump --archive --gzip
#     vol-<volume>.tar.zst.age    sentinel, arcane, fluxy session volumes
#     fishingbucket.tar.zst.age   FishingBucket data/ + runtime/ (SQLite)
#
# Parts whose container is not running (e.g. before cutover) are skipped.
# Copies older than keepDays are deleted. Restore: `age -d -i ~/.config/sops/age/keys.txt`
# then `docker compose run --rm -T fluxer restore - < fluxer.tar.zst` (see README).
#
# Credentials: /run/secrets/backup.env (sops: secrets/backup.env) with
#   RCLONE_CONFIG_B2_ACCESS_KEY_ID=...  RCLONE_CONFIG_B2_SECRET_ACCESS_KEY=...
{
  config,
  pkgs,
  site,
  ...
}: let
  bucket = site.names.fluxerBackupBucket;
  keepDays = 30;
  # Admin age key (same recipient as ../.sops.yaml's &admin; Vaultwarden: nixos-age/admin).
  recipient = "age165rxfe0vfyxx0gr3ywemvn5rcp283rkjvnvpmlhld5rn8fvhfq5scvd9ae";
  uid = toString config.apps.uid;
  docker = "${config.virtualisation.docker.rootless.package}/bin/docker";
in {
  apps.secrets."backup.env" = {};

  systemd.services.apps-backup = {
    description = "Back up Fluxer and the bots to B2 (age-encrypted)";
    after = ["network-online.target"];
    wants = ["network-online.target"];
    unitConfig.ConditionPathExists = "/run/secrets/backup.env";
    path = with pkgs; [
      coreutils
      age
      rclone
      zstd
    ];
    environment = {
      XDG_RUNTIME_DIR = "/run/user/${uid}";
      DOCKER_HOST = "unix:///run/user/${uid}/docker.sock";
      RCLONE_CONFIG_B2_TYPE = "s3";
      RCLONE_CONFIG_B2_PROVIDER = "Other";
      RCLONE_CONFIG_B2_ENDPOINT = "https://s3.us-east-005.backblazeb2.com";
      RCLONE_CONFIG_B2_REGION = "us-east-005";
      RCLONE_CONFIG_B2_NO_CHECK_BUCKET = "true";
      RCLONE_S3_CHUNK_SIZE = "64M";
    };
    serviceConfig = {
      Type = "oneshot";
      User = "apps";
      Group = "apps";
      EnvironmentFile = "/run/secrets/backup.env";
      Nice = 10;
      IOSchedulingClass = "idle";
      PrivateTmp = true;
      CacheDirectory = "apps-backup";
      CacheDirectoryMode = "0700";
      NoNewPrivileges = true;
      TimeoutStartSec = "3h";
    };
    script = ''
      set -uo pipefail
      stamp=$(date -u +%Y%m%dT%H%M%SZ)
      dest="b2:${bucket}/fluxer/$stamp"
      failed=()

      running() { [ "$(${docker} inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" = true ]; }
      # put <name> <command...>: stream the command's output, encrypted, to B2.
      put() {
        local name=$1; shift
        echo "== $name"
        if "$@" | age -r ${recipient} | rclone rcat "$dest/$name.age"; then
          echo "   ok $(rclone size --json "$dest/$name.age" | grep -o '"bytes":[0-9]*')"
        else
          echo "   FAILED" >&2; failed+=("$name")
        fi
      }

      # put_paused: the same, but the command's output goes to the disk first (encrypted).
      put_paused() {
        local name=$1 file=$CACHE_DIRECTORY/$1.age; shift
        echo "== $name, to the disk"
        if "$@" | age -r ${recipient} > "$file"; then
          echo "   written; now the upload"
          if rclone copyto "$file" "$dest/$name.age"; then
            echo "   ok $(rclone size --json "$dest/$name.age" | grep -o '"bytes":[0-9]*')"
          else
            echo "   FAILED" >&2; failed+=("$name")
          fi
        else
          echo "   FAILED" >&2; failed+=("$name")
        fi
        rm -f "$file"
      }

      if running fluxer-db; then
        put fluxer-db.pgdump ${docker} exec fluxer-db pg_dump -U fluxer -d fluxer -Fc --no-owner --no-acl
      fi
      if running fluxer-fluxer-1; then
        put_paused fluxer.tar.zst ${docker} exec fluxer-fluxer-1 fluxerd backup --out -
      fi
      if running pluralkit-db-1; then
        put pluralkit.pgdump ${docker} exec pluralkit-db-1 pg_dump -U postgres -Fc postgres
      fi
      if running bifrost_postgres; then
        put bifrost.pgdump ${docker} exec bifrost_postgres sh -c 'pg_dump -U "$POSTGRES_USER" -Fc "$POSTGRES_DB"'
      fi
      if running fluxy-mongo-1; then
        put fluxy-mongo.archive.gz ${docker} exec fluxy-mongo-1 mongodump --quiet --archive --gzip
      fi
      for v in sentinel_altcha_sentinel_data arcane_arcane-data fluxy_gateway_session; do
        if ${docker} volume inspect "$v" >/dev/null 2>&1; then
          put "vol-$v.tar.zst" ${pkgs.bash}/bin/bash -c "${docker} run --rm -v $v:/v:ro alpine:3 tar -C /v -cf - . | zstd -q -T0"
        fi
      done
      if [ -d ${config.apps.home}/FishingBucket/data ]; then
        # Files belong to the container's uid 1000, so read them through a container.
        put fishingbucket.tar.zst ${pkgs.bash}/bin/bash -c "${docker} run --rm -v ${config.apps.home}/FishingBucket:/fb:ro alpine:3 tar -C /fb -cf - data runtime | zstd -q -T0"
      fi

      echo "== prune copies older than ${toString keepDays} days"
      rclone delete --min-age ${toString keepDays}d "b2:${bucket}/fluxer/" || failed+=(prune)
      rclone rmdirs --leave-root "b2:${bucket}/fluxer/" 2>/dev/null || true

      if [ ''${#failed[@]} -gt 0 ]; then
        echo "failed: ''${failed[*]}" >&2
        exit 1
      fi
    '';
  };

  systemd.timers.apps-backup = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "*-*-* 03:30:00";
      RandomizedDelaySec = "15m";
      Persistent = true;
    };
  };
}
