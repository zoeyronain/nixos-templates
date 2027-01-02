# Sunbird (https://sunbird.tools): plugins for Discord's native client, "Discord Phoenix".
#
# Upstream installs with a script, and both parts update themselves in the home folder,
# so Nix only provides what they need to run here:
#  - `sunbird` runs the upstream installer the first time (it shows a menu; keep the
#    recommended build), then starts Discord with Sunbird. The installer also adds the
#    "Sunbird" app menu entry.
#  - brotli and node unpack Discord's package (node also comes from system/cli-tools.nix).
#  - nix-ld provides the loader and libraries for the prebuilt binaries. They must be in
#    the global list: the menu entry starts the launcher directly, not through `sunbird`.
#  - `sync-sunbird HOME` brings the settings over from another install (below).
#
# Files: ~/.local/opt/discord-phoenix (Discord), ~/.local/share/sunbird (launcher and
# loader), ~/.local/share/discord-phoenix (data).
# Remove: curl -fsSL https://assets.sunbird.tools/plugins/install-discord.sh | sh -s -- --uninstall
{
  flake.modules.nixos.desktop = {pkgs, ...}: let
    # Discord plays videos and AAC sound through the system's GStreamer. Its plugins are
    # in the nix-ld library folder (list below), which GStreamer does not search by itself.
    gstPlugins = "/run/current-system/sw/share/nix-ld/lib/gstreamer-1.0";

    sunbird = pkgs.writeShellApplication {
      name = "sunbird";
      runtimeInputs = with pkgs; [brotli curl nodejs];
      text = ''
        launcher="''${XDG_DATA_HOME:-$HOME/.local/share}/sunbird/sunbird"
        if [ ! -x "$launcher" ]; then
          # Downloaded whole first, so a broken download never runs half a script.
          script=$(mktemp)
          trap 'rm -f "$script"' EXIT
          curl -fsSL --proto '=https' -o "$script" \
            https://assets.sunbird.tools/plugins/install-discord.sh
          sh "$script"
          rm -f "$script"
          [ -x "$launcher" ] || exit 0 # Sunbird was unticked in the menu
        fi
        export GST_PLUGIN_SYSTEM_PATH_1_0="''${GST_PLUGIN_SYSTEM_PATH_1_0:-${gstPlugins}}"
        exec "$launcher" "$@"
      '';
    };

    # `sync-sunbird HOME`: bring Sunbird's settings, plugins, themes and plugin data over from
    # another home: an old drive's /home/<user>, or a restored backup.
    #  - It copies, never links, and only reads the other side.
    #  - It refuses while Discord runs here (databases would be mixed), and backs up what is
    #    here to discord-phoenix.bak-<time> first. Backups are never deleted.
    #  - Caches, logs and lock files are neither copied nor removed.
    #  - The login is not in these files but in the keyring, so a new install asks for it once.
    # `-n` only shows what would change, also while Discord runs.
    syncSunbird = pkgs.writeShellApplication {
      name = "sync-sunbird";
      runtimeInputs = with pkgs; [coreutils procps rsync];
      text = ''
        usage() { echo "usage: sync-sunbird [-n|--dry-run] OTHER_HOME   (such as /mnt/old/home/$USER)" >&2; exit 2; }
        dry=() from=
        for arg in "$@"; do
          case "$arg" in
            -n|--dry-run) dry=(-n) ;;
            -*) usage ;;
            *) [ -z "$from" ] || usage; from=$arg ;;
          esac
        done
        [ -n "$from" ] || usage

        src="$from/.local/share/discord-phoenix"
        dst="$HOME/.local/share/discord-phoenix"
        skip=(--exclude='/store/' --exclude='/crashes/' --exclude='/voice-logs/' --exclude='/notification-icons/'
              --exclude='/sunbird/cache/' --exclude='/sunbird/unclean-starts' --exclude='/component_crx_cache/'
              --exclude='/extensions_crx_cache/' --exclude='/GPUPersistentCache/' --exclude='/Default/Cache/'
              --exclude='/Default/Code Cache/' --exclude='/Default/GPUCache/' --exclude='/Default/Dawn*Cache/'
              --exclude='/chrome_debug.log' --exclude='/app.lock' --exclude='/app.port' --exclude='*.json.lock'
              --exclude='Singleton*')

        if [ ! -d "$src/sunbird" ]; then
          echo "error: no Sunbird data in $src" >&2
          exit 1
        fi
        if [ -L "$dst" ]; then
          echo "error: $dst is a symlink; it must be a real folder of this install" >&2
          exit 1
        fi
        if [ "$(realpath "$src")" = "$(realpath -m "$dst")" ]; then
          echo "error: that is this home itself" >&2
          exit 1
        fi
        if [ ''${#dry[@]} -eq 0 ] && pgrep -u "$(id -u)" -x discord-phoenix >/dev/null; then
          echo "error: Discord is running; quit it from the tray first" >&2
          exit 1
        fi

        if [ ''${#dry[@]} -eq 0 ]; then
          if [ -d "$dst" ]; then
            bak="$dst.bak-$(date +%Y-%m-%d-%H%M%S)"
            echo "backing up $dst -> $bak"
            rsync -a "''${skip[@]}" "$dst/" "$bak/"
          fi
          mkdir -p "$dst"
        fi
        # One snapshot with --delete, so database files of two moments never mix.
        rsync -a --delete --itemize-changes "''${dry[@]}" "''${skip[@]}" "$src/" "$dst/"
        [ ''${#dry[@]} -gt 0 ] || echo "done; start it with: sunbird"
      '';
    };

    # NVENC/NVDEC/CUDA for streams: must be the running driver's own libraries, so link
    # to its fixed path (dangling, and ignored, without an NVIDIA driver).
    nvidiaLibs = pkgs.runCommand "nix-ld-nvidia-libs" {} ''
      mkdir -p $out/lib
      for lib in libcuda.so.1 libnvcuvid.so.1 libnvidia-encode.so.1 libnvidia-ml.so.1; do
        ln -s /run/opengl-driver/lib/$lib $out/lib/$lib
      done
    '';
  in {
    environment.systemPackages = [sunbird syncSunbird pkgs.brotli];

    # For the whole session: the menu entry starts the launcher directly, not `sunbird`.
    environment.sessionVariables.GST_PLUGIN_SYSTEM_PATH_1_0 = gstPlugins;
    # TLS for GStreamer's HTTP source, so videos stream instead of downloading first.
    services.gnome.glib-networking.enable = true;

    programs.nix-ld.enable = true;
    programs.nix-ld.libraries = with pkgs; [
      # Discord and its media engine
      fontconfig
      libpulseaudio
      libva
      pipewire
      # its bundled Chromium (CEF)
      alsa-lib
      at-spi2-core
      cups
      dbus
      expat
      glib
      libgbm
      libGL
      libx11
      libxcb
      libxcomposite
      libxdamage
      libxext
      libxfixes
      libxkbcommon
      libxrandr
      nspr
      nss
      pciutils
      speechd-minimal
      systemd
      vulkan-loader
      wayland
      nvidiaLibs
      # video playback and AAC sound (see gstPlugins)
      gst_all_1.gstreamer
      gst_all_1.gst-plugins-base
      gst_all_1.gst-plugins-good
      gst_all_1.gst-plugins-bad
      gst_all_1.gst-libav
    ];
  };
}
