# Login screen: tuigreet, listing every installed Wayland session.
{
  flake.modules.nixos.desktop = {
    config,
    lib,
    pkgs,
    ...
  }: {
    services.greetd = {
      enable = true;
      settings.default_session = {
        command = "${lib.getExe pkgs.tuigreet} --time --remember --remember-session --sessions ${config.services.displayManager.sessionData.desktops}/share/wayland-sessions";
        user = "greeter";
      };
    };
  };
}
