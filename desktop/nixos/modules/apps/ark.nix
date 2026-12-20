# Ark extracts and creates archives. Luciole (modules/apps/luciole.nix) is the default
# for the archive types its desktop entry lists; Ark stays installed and is the default
# for the rest, which Luciole does not claim.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: let
    lucioleTypes = [
      "application/gzip"
      "application/x-compressed-tar"
      "application/x-tar"
      "application/x-bzip2"
      "application/x-bzip-compressed-tar"
      "application/x-bzip2-compressed-tar"
      "application/x-xz"
      "application/x-xz-compressed-tar"
      "application/zstd"
      "application/x-zstd-compressed-tar"
      "application/zip"
      "application/x-7z-compressed"
      "application/vnd.rar"
      "application/x-rar"
      "application/x-rar-compressed"
    ];
    arkTypes = [
      "application/x-bzip"
      "application/x-lzma"
      "application/x-lzma-compressed-tar"
      "application/x-lz4-compressed-tar"
      "application/x-cpio"
    ];
    defaults = app:
      map (t: {
        name = t;
        value = app;
      });
  in {
    home.packages = [pkgs.kdePackages.ark];
    xdg.mimeApps = {
      enable = true;
      defaultApplications = builtins.listToAttrs (
        defaults "dev.noctalia.luciole.desktop" lucioleTypes
        ++ defaults "org.kde.ark.desktop" arkTypes
      );
    };
  };
}
