# ~/.waterfox points at the live profile on the CachyOS home (mounted by the
# desktop host), not a copy: it holds cookies and logins and must stay writable.
# The path comes from the private site repo (site.paths.desktop_waterfox).
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
in {
  flake.modules.homeManager.desktop = {config, ...}: {
    home.file.".waterfox".source =
      config.lib.file.mkOutOfStoreSymlink site.paths.desktop_waterfox;
  };
}
