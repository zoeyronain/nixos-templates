# ViceLauncher (https://github.com/LuckyHead11/ViceLauncher): launcher that starts Windows
# builds with Proton. The program is not packaged: unpack a release by hand into
# ~/.local/share/ViceLauncher/app (VICELAUNCHER_DIR overrides); it updates itself there.
# `vicelauncher` and the app menu entry start it from that folder.
#
# It has to run inside Steam's compatibility environment (steam-run). It calls Steam's
# container tool (pressure-vessel) itself, and outside of steam-run that stops with
# "bwrap: execvp true: No such file or directory": the tool's first check runs in a
# sandbox without /run, where NixOS keeps its commands, and the next step needs an
# ld.so.cache, which NixOS does not have. (Lucid and VODKA use umu-run, whose package
# brings such an environment along.)
#
# steam-run has its own /usr and /etc, so the Protons and the MangoHud layer that steam.nix
# links there for other launchers are added to it again below.
#
# Icon: copy the release's logo.png to
# ~/.local/share/icons/hicolor/256x256/apps/io.github.luckyhead11.ViceLauncher.png
{
  flake.modules.nixos.gaming = {
    config,
    pkgs,
    ...
  }: let
    appId = "io.github.luckyhead11.ViceLauncher";

    links = pkgs.runCommand "vicelauncher-links" {} ''
      mkdir -p $out/share/steam/compatibilitytools.d $out/etc/vulkan/implicit_layer.d
      ln -s ${config.environment.etc."proton-cachyos".source} $out/share/steam/compatibilitytools.d/proton-cachyos
      ln -s ${pkgs.proton-ge-bin.steamcompattool} $out/share/steam/compatibilitytools.d/proton-ge
      ln -s ${pkgs.mangohud}/share/vulkan/implicit_layer.d/*.json $out/etc/vulkan/implicit_layer.d/
    '';

    steamRun =
      (config.programs.steam.package.override (old: {
        extraPkgs = p: (old.extraPkgs or (_: [])) p ++ [links];
      })).run;

    vicelauncher = pkgs.writeShellScriptBin "vicelauncher" ''
      cd "''${VICELAUNCHER_DIR:-$HOME/.local/share/ViceLauncher/app}" || exit 1
      exec ${steamRun}/bin/steam-run ./vicelauncher "$@"
    '';

    desktopItem = pkgs.makeDesktopItem {
      name = appId; # matches the window, so docks show the right icon
      desktopName = "ViceLauncher";
      genericName = "Game Launcher";
      exec = "vicelauncher";
      icon = appId;
      categories = ["Game"];
      startupWMClass = appId;
    };
  in {
    environment.systemPackages = [vicelauncher desktopItem];
  };
}
