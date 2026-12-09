{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [
      pkgs.vesktop
      pkgs.telegram-desktop

      # `sync-vesktop`: copy Vesktop's settings from the CachyOS install into this one.
      # CachyOS's @home is mounted at /mnt/cachyos-home (hosts/desktop). Only the
      # settings, themes and state are copied; caches, crash dumps and sessionData (the
      # logged-in Electron session) are left alone. Close Vesktop first. Nothing is
      # deleted here. `sync-vesktop -n` shows what would change without copying.
      (pkgs.writeShellApplication {
        name = "sync-vesktop";
        runtimeInputs = [pkgs.rsync];
        text = ''
          src="''${CACHYOS_HOME:-/mnt/cachyos-home/${username}}/.config/vesktop"
          dst="$HOME/.config/vesktop"

          if [ ! -d "$src" ]; then
            echo "error: $src not found (is /mnt/cachyos-home mounted? set CACHYOS_HOME)" >&2
            exit 1
          fi
          # Electron keeps SingletonLock -> "<host>-<pid>" while the app runs.
          lock="$(readlink "$dst/SingletonLock" 2>/dev/null || true)"
          if [ -n "$lock" ] && kill -0 "''${lock##*-}" 2>/dev/null; then
            echo "error: Vesktop is running (pid ''${lock##*-}); close it first" >&2
            exit 1
          fi

          mkdir -p "$dst"
          rsync -a --itemize-changes "$@" \
            --include='/settings/***' \
            --include='/themes/***' \
            --include='/settings.json' \
            --include='/state.json' \
            --exclude='*' \
            "$src/" "$dst/"
        '';
      })
    ];
  };
}
