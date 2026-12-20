# The Lounge (the self-hosted web IRC client) as a desktop app: `thelounge` is a small
# Electron shell (_thelounge/main.js) around the web client, with a tray icon.
#  - Closing the window hides it to the tray; tray click toggles it, the tray menu (or
#    Ctrl+Q) quits. `thelounge --hidden` starts in the tray (login autostart).
#  - One instance: starting it again shows the running window.
#  - The tray icon turns to the "alerted" one while The Lounge shows a highlight or a
#    private message (it follows the page's favicon).
#  - Notifications are allowed; links to other sites open in the default browser.
#  - Profile (login): ~/.config/thelounge-app. Window class: thelounge.
# The address comes from the private site repo (thelounge.<site.domain.lab>). Uses the
# same Electron as Vesktop. Replaces the WebCatalog wrapper from CachyOS.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
  url = "https://thelounge.${site.domain.lab}";
in {
  flake.modules.homeManager.desktop = {pkgs, ...}: let
    img = name: hash:
      pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/thelounge/thelounge/70db8bcb6faf98e9c2a09018e26c28ae3eaa0b09/client/public/img/${name}";
        inherit hash;
      };
    icon = img "logo-grey-bg-192x192px.png" "sha256-QY8LUQ64KFWDT7LJeNALRfMRZpLrno57NsgN1uOLtX4=";
    iconAlerted = img "icon-alerted-grey-bg-192x192px.png" "sha256-gvcKlvdCESvKtDd9b3jkxktjgrHybKB+u9WvVPP8sNs=";
    svgIcon = img "logo-grey-bg.svg" "sha256-ehV6nL+7nzJRYPv5jWz85nYC4lsaJO7tHq0NNqOzrUs=";

    thelounge = pkgs.runCommand "thelounge-app" {nativeBuildInputs = [pkgs.makeWrapper];} ''
      app=$out/share/thelounge-app
      mkdir -p $app $out/bin
      cp ${./_thelounge/main.js} $app/main.js
      cp ${icon} $app/icon.png
      cp ${iconAlerted} $app/icon-alerted.png
      echo '{"name":"thelounge","version":"1.0.0","main":"main.js"}' >$app/package.json
      makeWrapper ${pkgs.electron}/bin/electron $out/bin/thelounge \
        --add-flags $app \
        --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}}" \
        --set THELOUNGE_URL ${url}
    '';
  in {
    home.packages = [thelounge];
    xdg.dataFile."icons/hicolor/scalable/apps/thelounge.svg".source = svgIcon;
    xdg.desktopEntries.thelounge = {
      name = "The Lounge";
      genericName = "IRC Client";
      exec = "thelounge";
      icon = "thelounge";
      categories = ["Network" "Chat" "IRCClient"];
      settings.StartupWMClass = "thelounge";
    };
  };
}
