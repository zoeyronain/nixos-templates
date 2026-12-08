{
  flake.modules.homeManager.dev = {
    lib,
    pkgs,
    ...
  }: {
    programs.vscode.enable = true;
    home.packages = [pkgs.antigravity-ide];

    # Antigravity (Electron) picks where to keep its login from XDG_CURRENT_DESKTOP,
    # and under Hyprland it ends up with a backend that stores nothing: the sign-in is
    # lost on every exit, so the welcome screen returns. Name the keyring (gnome-keyring
    # is unlocked at login, see desktop/greetd.nix) in argv.json.
    # argv.json is written by the app (crash-reporter-id) and Antigravity reads it as
    # JSONC, so edit it in place instead of linking a read-only store file: add the line
    # once, never overwrite what is there.
    home.activation.antigravityPasswordStore = lib.hm.dag.entryAfter ["writeBoundary"] ''
      argv="$HOME/.antigravity-ide/argv.json"
      if [ ! -e "$argv" ]; then
        mkdir -p "$(dirname "$argv")"
        printf '{\n\t"password-store": "gnome-libsecret"\n}\n' > "$argv"
      elif ! grep -q '"password-store"' "$argv"; then
        ${pkgs.gnused}/bin/sed -i '0,/^{/s//{\n\t"password-store": "gnome-libsecret",/' "$argv"
      fi
    '';
  };
}
