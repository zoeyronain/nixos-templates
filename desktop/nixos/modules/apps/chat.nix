{
  flake.modules.homeManager.desktop = {
    lib,
    osConfig,
    pkgs,
    ...
  }: let
    cachyos = osConfig.desktop.cachyos.present;

    syncVesktop =
      # `sync-vesktop`: copy Vesktop's settings AND login session from the CachyOS
      # install into this one. It reads the CachyOS home through the one /mnt/cachyos mount
      # (desktop.cachyos.home = /mnt/cachyos/@home/<user>), the same path Waterfox uses.
      #
      # Built so the Waterfox mishap cannot repeat (two installs and app versions writing
      # one live profile through a symlink, which reset the session):
      #  - it COPIES, never links; the CachyOS side is only read, never written;
      #  - it refuses if ~/.config/vesktop is a symlink (it must be a real directory
      #    that belongs to this install) or if Vesktop is running here;
      #  - before changing anything it backs up the current config to
      #    ~/.config/vesktop.bak-<time> (caches left out); backups are never deleted;
      #  - the session (sessionData) is replaced as a whole snapshot with rsync --delete,
      #    so LevelDB/SQLite files from two different moments are never mixed. Caches
      #    and the Electron lock files are neither copied nor removed;
      #  - settings, themes and the two JSON files are copied without deleting anything.
      # `sync-vesktop -n` is a dry run, `--no-session` copies only the settings.
      # Caveat: Chromium encrypts cookies with a key held in the keyring; if this
      # install's keyring differs, cookies may not decrypt and Discord asks you to sign
      # in again (the login token itself is in Local Storage).
      pkgs.writeShellApplication {
        name = "sync-vesktop";
        runtimeInputs = [pkgs.rsync pkgs.coreutils];
        text = ''
          dry=() session=1
          for arg in "$@"; do
            case "$arg" in
              -n|--dry-run) dry=(-n) ;;
              --no-session) session=0 ;;
              *) echo "usage: sync-vesktop [-n|--dry-run] [--no-session]" >&2; exit 2 ;;
            esac
          done

          src="''${CACHYOS_HOME:-${osConfig.desktop.cachyos.home}}/.config/vesktop"
          dst="$HOME/.config/vesktop"
          # Never copied: caches (re-created) and Electron's lock files (per run).
          caches=(--exclude='/Cache/' --exclude='/Code Cache/' --exclude='/GPUCache/'
                  --exclude='/DawnWebGPUCache/' --exclude='/DawnGraphiteCache/'
                  --exclude='/GPUPersistentCache/' --exclude='/arrpc-detectable-db.json'
                  --exclude='Singleton*')

          if [ ! -d "$src" ]; then
            echo "error: $src not found (is /mnt/cachyos mounted? set CACHYOS_HOME)" >&2
            exit 1
          fi
          if [ -L "$dst" ]; then
            echo "error: $dst is a symlink; it must be a real directory of this install" >&2
            exit 1
          fi
          # Electron keeps SingletonLock -> "<host>-<pid>" while the app runs.
          lock="$(readlink "$dst/SingletonLock" 2>/dev/null || true)"
          if [ -n "$lock" ] && kill -0 "''${lock##*-}" 2>/dev/null; then
            echo "error: Vesktop is running (pid ''${lock##*-}); close it first" >&2
            exit 1
          fi

          if [ ''${#dry[@]} -eq 0 ] && [ -d "$dst" ]; then
            bak="$dst.bak-$(date +%Y-%m-%d-%H%M%S)"
            echo "backing up $dst -> $bak"
            rsync -a --exclude='/sessionData/Cache/' --exclude='/sessionData/Code Cache/' \
              --exclude='/sessionData/GPUCache/' --exclude='/Code Cache/' --exclude='/Crashpad/' \
              "$dst/" "$bak/"
          fi
          mkdir -p "$dst"

          echo "== settings, themes, state (nothing deleted)"
          rsync -a --itemize-changes "''${dry[@]}" \
            --include='/settings/***' --include='/themes/***' \
            --include='/settings.json' --include='/state.json' --exclude='*' \
            "$src/" "$dst/"

          if [ "$session" = 1 ]; then
            if [ -d "$src/sessionData" ]; then
              echo "== session (replaced as one snapshot)"
              mkdir -p "$dst/sessionData"
              rsync -a --delete --itemize-changes "''${dry[@]}" "''${caches[@]}" \
                "$src/sessionData/" "$dst/sessionData/"
            else
              echo "note: no sessionData in $src, session not copied" >&2
            fi
          fi
        '';
      };
  in {
    home.packages =
      [
        pkgs.fluxer-bin
        pkgs.vesktop
        pkgs.telegram-desktop
        pkgs.signal-desktop
      ]
      # Only while a CachyOS install exists to copy from (not with `standalone`).
      ++ lib.optional cachyos syncVesktop;

    # Fresh install: pull Vesktop from CachyOS once, at the first activation, before
    # Vesktop's first start creates an empty config of its own (which is what happened:
    # nothing ran sync-vesktop). Only while ~/.config/vesktop does not exist, so a config
    # that belongs to this install is never touched; later syncs are `sync-vesktop` by
    # hand. A failure (CachyOS disk missing, ...) only warns, activation goes on.
    home.activation.vesktopFirstSync = lib.mkIf cachyos (lib.hm.dag.entryAfter ["linkGeneration"] ''
      if [ ! -e "$HOME/.config/vesktop" ]; then
        if [ -n "''${DRY_RUN:-}" ]; then
          echo "would run sync-vesktop (no ~/.config/vesktop yet)"
        else
          ${lib.getExe syncVesktop} || echo "warning: sync-vesktop failed, run it by hand" >&2
        fi
      fi
    '');
  };
}
