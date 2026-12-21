# Loupe (GNOME Image Viewer): the default for every image type its desktop entry lists.
# Without it images opened in ungoogled-chromium. Existing ~/.config/mimeapps.list files
# don't pick up new defaults (modules/desktop/mimeapps.nix): set them with `xdg-mime`.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: let
    types = [
      "image/apng"
      "image/avif"
      "image/bmp"
      "image/gif"
      "image/heic"
      "image/jp2"
      "image/jpeg"
      "image/jxl"
      "image/png"
      "image/qoi"
      "image/svg+xml"
      "image/svg+xml-compressed"
      "image/tiff"
      "image/vnd.microsoft.icon"
      "image/webp"
      "image/x-dds"
      "image/x-exr"
      "image/x-jp2-codestream"
      "image/x-portable-anymap"
      "image/x-portable-bitmap"
      "image/x-portable-graymap"
      "image/x-portable-pixmap"
      "image/x-qoi"
      "image/x-tga"
      "image/x-win-bitmap"
      "image/x-xbitmap"
      "image/x-xpixmap"
    ];
  in {
    home.packages = [pkgs.loupe];
    xdg.mimeApps = {
      enable = true;
      defaultApplications = builtins.listToAttrs (map (t: {
          name = t;
          value = "org.gnome.Loupe.desktop";
        })
        types);
    };
  };
}
