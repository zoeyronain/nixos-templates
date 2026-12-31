# The monitor maker's color profiles in ~/.local/share/icc, where GIMP, Krita, darktable
# and others look for them. The files are the maker's, so they live in the private site
# repo. Nothing applies them to the whole screen: Hyprland can (`icc` in the site's
# monitors.lua), but that replaces `cm = "hdr"` and turns HDR off.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
in {
  flake.modules.homeManager.desktop = {
    xdg.dataFile."icc" = {
      source = "${inputs.site}/${site.paths.desktop_icc}";
      recursive = true;
    };
  };
}
