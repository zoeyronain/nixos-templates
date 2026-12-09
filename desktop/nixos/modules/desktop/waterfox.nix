# While a CachyOS install exists (desktop.cachyos.present, the default), ~/.waterfox
# points at the live profile on the CachyOS home (mounted by the desktop host), not a
# copy: it holds cookies and logins and must stay writable. The path comes from
# desktop.cachyos.home (the CachyOS @home under the one /mnt/cachyos mount).
# Without CachyOS (`standalone` aspect) ~/.waterfox is an ordinary local directory and
# the profile lives in this home; copy it over before the CachyOS disk goes.
{
  flake.modules.homeManager.desktop = {
    config,
    lib,
    osConfig,
    ...
  }: let
    cachyos = osConfig.desktop.cachyos.present;
  in {
    home.file.".waterfox" = lib.mkIf cachyos {
      source = config.lib.file.mkOutOfStoreSymlink "${osConfig.desktop.cachyos.home}/.waterfox";
    };

    # A real directory, created if missing and never touched after.
    home.activation.waterfoxDir = lib.mkIf (!cachyos) (lib.hm.dag.entryAfter ["linkGeneration"] ''
      mkdir -p "$HOME/.waterfox"
    '');
  };
}
