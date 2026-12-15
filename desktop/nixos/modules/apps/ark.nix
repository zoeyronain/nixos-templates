# Ark extracts and creates archives; it is the default app for the common archive types
# (Nemo opens them with it on double-click).
{
  flake.modules.homeManager.desktop = {pkgs, ...}: let
    archiveTypes = [
      "application/gzip"
      "application/x-compressed-tar"
      "application/x-tar"
      "application/x-bzip"
      "application/x-bzip2"
      "application/x-bzip-compressed-tar"
      "application/x-bzip2-compressed-tar"
      "application/x-xz"
      "application/x-xz-compressed-tar"
      "application/x-lzma"
      "application/x-lzma-compressed-tar"
      "application/zstd"
      "application/x-zstd-compressed-tar"
      "application/x-lz4-compressed-tar"
      "application/zip"
      "application/x-7z-compressed"
      "application/vnd.rar"
      "application/x-cpio"
    ];
  in {
    home.packages = [pkgs.kdePackages.ark];
    xdg.mimeApps = {
      enable = true;
      defaultApplications = builtins.listToAttrs (map (t: {
          name = t;
          value = "org.kde.ark.desktop";
        })
        archiveTypes);
    };
  };
}
