# Nightly backup of what exists only on this machine to Backblaze B2, with restic: encrypted
# here, only changes are uploaded, older versions are kept.
#
#   s3://<desktop-backup-bucket>/desktop   a restic repository
#
# Runs at 18:00, or after the next start when the desktop was off, from a frozen btrfs
# snapshot of /home, so browsers and mail can stay open. It gets CPU and disk only when
# nothing else wants them, and uploads at most `uploadLimit`.
#
# In it: the folders listed below, without caches and build output. NOT in it: games,
# ~/Downloads, the trash, ~/Nextcloud (the server has it), the data HDD.
#
# Key and password: secrets/backup.env, written by <repo>/scripts/backup-secret.sh desktop.
# Without that file this module does nothing. Commands and restore: README, "Backup".
{
  config,
  inputs,
  ...
}: let
  inherit (config.my) username;
  site = import "${inputs.site}/site.nix";
  secretFile = ../../../secrets/backup.env;
  uploadLimit = 2500; # KiB/s, 20 Mbit/s: leaves room for games and calls

  snapshot = "/var/lib/desktop-backup/home";
  home = "${snapshot}/${username}";

  # Folders and files in the home folder. One that is missing is skipped with a message.
  include = [
    "projects"
    ".config"
    ".waterfox"
    ".ssh"
    ".gnupg"
    ".pki"
    ".kube"
    ".aws"
    ".docker"
    ".claude"
    ".claude.json"
    ".gemini"
    ".zsh_history"
    ".face.png"
    "Pictures"
    "Wallpapers"
    "from-old-wd"
    "sgs2-saves-backup"
    ".local/share/Steam/userdata"
  ];
  # All of ~/.local/share is included except these: games, programs and downloads.
  skipShare = ["Steam" "ViceLauncher" "Trash" "flatpak" "NuGet" "PengVIn" "pnpm" "umu" "vodka" "vulkan"];
  # Windows games keep their saves in the "user folder" of their Proton prefix.
  prefixes = [
    ".local/share/Steam/steamapps/compatdata/*/pfx"
    ".local/share/ViceLauncher/ports/*/compatdata/pfx"
  ];

  exclude =
    map (p: "${home}/${p}") [
      ".config/thunderbird" # the old profile; Betterbird has its contents
      ".config/Code/CachedData"
      ".claude/shell-snapshots"
      ".local/share/PrismLauncher/assets"
      ".local/share/PrismLauncher/libraries"
    ]
    ++ [
      # browsers and Electron apps
      "cache2"
      "Cache"
      "CachedData"
      "Code Cache"
      "GPUCache"
      "Dawn*Cache"
      "ShaderCache"
      "CacheStorage"
      "startupCache"
      "Crashpad"
      # projects
      "node_modules"
      "target"
      ".direnv"
      ".devenv"
      ".gradle"
      "__pycache__"
      # Wine prefixes
      "${snapshot}/**/steamuser/AppData/Local/Temp"
      "${snapshot}/**/steamuser/AppData/Local/larp*/cache*"
      "${snapshot}/**/steamuser/AppData/Local/Programs"
    ];
in {
  configurations.nixos.desktop.module = {
    config,
    lib,
    pkgs,
    ...
  }:
    lib.mkIf (builtins.pathExists secretFile) {
      sops.secrets."backup.env" = {
        sopsFile = secretFile;
        format = "binary";
      };

      services.restic.backups.desktop = {
        repository = "s3:https://s3.us-east-005.backblazeb2.com/${site.names.desktopBackupBucket}/desktop";
        environmentFile = config.sops.secrets."backup.env".path;
        initialize = true;
        backupPrepareCommand = ''
          #!${pkgs.runtimeShell}
          set -eu
          PATH=${lib.makeBinPath [pkgs.btrfs-progs pkgs.coreutils]}
          mkdir -p -m 0700 ${dirOf snapshot}
          # Left over when the last run was cut off.
          [ ! -e ${snapshot} ] || btrfs subvolume delete ${snapshot}
          btrfs subvolume snapshot -r /home ${snapshot}
        '';
        dynamicFilesFrom = ''
          #!${pkgs.runtimeShell}
          set -eu
          shopt -s nullglob dotglob
          cd ${home}
          for p in ${lib.escapeShellArgs include}; do
            if [ -e "$p" ]; then echo "${home}/$p"; else echo "not there: $p" >&2; fi
          done
          for p in .local/share/*; do
            case ''${p##*/} in
              ${lib.concatStringsSep " | " skipShare}) ;;
              *) echo "${home}/$p" ;;
            esac
          done
          for p in ${lib.concatMapStringsSep " " (p: "${p}/drive_c/users/*/") prefixes}; do
            echo "${home}/''${p%/}"
          done
        '';
        backupCleanupCommand = ''
          #!${pkgs.runtimeShell}
          [ ! -e ${snapshot} ] || ${lib.getExe pkgs.btrfs-progs} subvolume delete ${snapshot}
        '';
        inherit exclude;
        # By machine only: the list of folders changes, and every new list would count as
        # a backup of its own, whose old versions are never removed.
        extraBackupArgs = ["--group-by host" "--exclude-caches" "--limit-upload ${toString uploadLimit}"];
        pruneOpts = ["--group-by host" "--limit-upload ${toString uploadLimit}" "--keep-daily 5" "--keep-weekly 3" "--keep-monthly 2"];
        runCheck = true;
        timerConfig = {
          OnCalendar = "*-*-* 18:00:00";
          Persistent = true;
        };
      };

      systemd.services.restic-backups-desktop = {
        onFailure = ["desktop-backup-failed.service"];
        environment.GOMAXPROCS = "4";
        serviceConfig = {
          Nice = 19;
          CPUSchedulingPolicy = "idle";
          IOSchedulingClass = "idle";
          CPUWeight = "idle";
          IOWeight = 10;
          MemoryHigh = "2G";
        };
      };

      systemd.services.desktop-backup-failed = {
        description = "Desktop notification: the backup failed";
        serviceConfig = {
          Type = "oneshot";
          User = username;
        };
        script = ''
          export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus
          ${lib.getExe pkgs.libnotify} -u critical -a "Backup" "Tonight's backup failed" \
            "See: journalctl -u restic-backups-desktop -e"
        '';
      };
    };
}
