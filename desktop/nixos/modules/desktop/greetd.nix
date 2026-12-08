# Login screen: Noctalia Greeter on greetd (nixpkgs module), the same greeter as the
# CachyOS install. It lists every installed Wayland session. Settings below are the
# CachyOS /var/lib/noctalia-greeter/greeter.toml; the palette, wallpapers and last
# session live in sync.toml, which Noctalia's Sync writes (scheme "Synced"), so they
# are not copied here.
{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.desktop = {
    services.displayManager.noctalia-greeter = {
      enable = true;
      # Let the user push the Noctalia appearance (wallpaper, palette) to the greeter
      # without an admin prompt.
      passwordlessSyncUsers = [username];
      settings = {
        appearance.scheme = "Synced";
        auth.allow_empty_password = true;
        keyboard.numlock = true;
        session.default = "Hyprland";
      };
    };
  };
}
