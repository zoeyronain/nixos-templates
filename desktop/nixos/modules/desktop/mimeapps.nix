# Home Manager links ~/.config/mimeapps.list into the read-only Nix store, so "Set as
# default" in a file manager's Open With dialog fails. Keep the defaults declared in
# xdg.mimeApps (waterfox.nix, file-manager.nix, ark.nix), but put them in a real,
# writable file: it is copied there when missing or still a store link. Later changes
# made in the GUI are kept; to re-apply the declared defaults, delete the file and run
# `nrs`.
{
  flake.modules.homeManager.desktop = {
    config,
    lib,
    pkgs,
    ...
  }: {
    xdg.configFile."mimeapps.list".enable = lib.mkForce false;

    home.activation.seedMimeapps = lib.hm.dag.entryAfter ["linkGeneration"] ''
      f="$HOME/.config/mimeapps.list"
      if [ -L "$f" ] || [ ! -e "$f" ]; then
        run ${pkgs.coreutils}/bin/rm -f "$f"
        run ${pkgs.coreutils}/bin/install -m 644 ${config.xdg.configFile."mimeapps.list".source} "$f"
      fi
    '';
  };
}
