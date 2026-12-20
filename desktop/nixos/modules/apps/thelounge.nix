# The Lounge (the self-hosted web IRC client) as a desktop app: `thelounge` opens it
# in a Chromium app window (no tabs or address bar) with a profile of its own, so the
# login stays apart from the browser. Replaces the WebCatalog wrapper from CachyOS.
# The address comes from the private site repo (thelounge.<site.domain.lab>).
# On Wayland Chromium ignores --class: the window class is chrome-<host>__-Default.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
  host = "thelounge.${site.domain.lab}";
in {
  flake.modules.homeManager.desktop = {pkgs, ...}: let
    icon = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/thelounge/thelounge/70db8bcb6faf98e9c2a09018e26c28ae3eaa0b09/client/public/img/logo-grey-bg.svg";
      hash = "sha256-ehV6nL+7nzJRYPv5jWz85nYC4lsaJO7tHq0NNqOzrUs=";
    };
    thelounge = pkgs.writeShellApplication {
      name = "thelounge";
      runtimeInputs = [pkgs.ungoogled-chromium];
      text = ''
        exec chromium --app="https://${host}" \
          --user-data-dir="''${XDG_DATA_HOME:-$HOME/.local/share}/thelounge-app" "$@"
      '';
    };
  in {
    home.packages = [thelounge];
    xdg.dataFile."icons/hicolor/scalable/apps/thelounge.svg".source = icon;
    xdg.desktopEntries.thelounge = {
      name = "The Lounge";
      genericName = "IRC Client";
      exec = "thelounge";
      icon = "thelounge";
      categories = ["Network" "Chat" "IRCClient"];
      settings.StartupWMClass = "chrome-${host}__-Default";
    };
  };
}
