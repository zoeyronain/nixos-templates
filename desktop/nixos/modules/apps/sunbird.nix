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
#
# Files: ~/.local/opt/discord-phoenix (Discord), ~/.local/share/sunbird (launcher and
# loader), ~/.local/share/discord-phoenix (data). Vesktop is separate and not touched.
# Remove: curl -fsSL https://assets.sunbird.tools/plugins/install-discord.sh | sh -s -- --uninstall
{
  flake.modules.nixos.desktop = {pkgs, ...}: let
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
        exec "$launcher" "$@"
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
    environment.systemPackages = [sunbird pkgs.brotli];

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
    ];
  };
}
