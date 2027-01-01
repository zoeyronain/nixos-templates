# Betterbird: a Thunderbird fork that can close to the tray on Linux (Thunderbird 162 only can
# on Windows). Not in nixpkgs, so nixpkgs' recipe for the prebuilt Thunderbird is reused with
# Betterbird's archive. To update, bump `version` and `hash`; the published sums are at
# https://www.betterbird.eu/downloads/sha256-153.txt (`nix hash convert --hash-algo sha256`).
#
# Starts at login from nixos-site desktop/hypr/hyprland.lua.
{
  flake.modules.homeManager.desktop = {
    lib,
    pkgs,
    ...
  }: let
    version = "153.9.0esr-bb15";
    dir = "betterbird-${version}";

    handles = [
      "message/rfc822"
      "x-scheme-handler/mailto"
      "x-scheme-handler/mid"
      "x-scheme-handler/net.thunderbird"
      "x-scheme-handler/webcal"
      "x-scheme-handler/webcals"
      "text/calendar"
      "application/x-extension-ics"
    ];

    unwrapped = pkgs.thunderbird-latest-bin-unwrapped.overrideAttrs (old: {
      pname = "betterbird-unwrapped";
      inherit version;
      src = pkgs.fetchurl {
        url = "https://www.betterbird.eu/downloads/LinuxArchive/betterbird-${version}.en-US.linux-x86_64.tar.xz";
        hash = "sha256-4ApGMELKvFsSlmlTkwKqX/ohtNEXBdNwnolZzXAPGW4=";
      };
      installPhase =
        builtins.replaceStrings
        ["thunderbird-bin-${old.version}/thunderbird" "thunderbird-bin-${old.version}" ".thunderbird-wrapped"]
        ["${dir}/betterbird" dir ".betterbird-wrapped"]
        old.installPhase;
      passthru =
        old.passthru
        // {
          applicationName = "Betterbird";
          binaryName = "betterbird";
        };
      meta =
        old.meta
        // {
          description = "Thunderbird fork that can close to the tray on Linux";
          homepage = "https://www.betterbird.eu/";
          mainProgram = "betterbird";
        };
    });

    desktopItem = pkgs.makeDesktopItem {
      name = "betterbird";
      desktopName = "Betterbird";
      genericName = "Email Client";
      exec = "betterbird --name betterbird %U";
      icon = "betterbird";
      startupWMClass = "betterbird";
      startupNotify = true;
      categories = ["Network" "Email" "Calendar"];
      mimeTypes = handles;
    };

    betterbird =
      (pkgs.wrapThunderbird unwrapped {
        pname = "betterbird";
        libName = dir;
        # Only a default: a value set in Settings > General wins.
        extraPrefs = ''
          defaultPref("mail.closeToTray", true);
        '';
      })
      .overrideAttrs (old: {
        # Betterbird would open Thunderbird's own profile (~/.config/thunderbird), which a
        # newer version wrote last. It gets its own, converted from that one on 2027-01-01.
        buildCommand =
          old.buildCommand
          + ''
            wrapProgram $out/bin/betterbird --run 'mkdir -p -m 700 "$HOME/.config/betterbird/profile"; set -- --profile "$HOME/.config/betterbird/profile" "$@"'
            # The wrapper's menu entry is a web browser's (http links, private windows).
            rm $out/share/applications/betterbird.desktop
            cp ${desktopItem}/share/applications/betterbird.desktop $out/share/applications/
          '';
      });
  in {
    home.packages = [betterbird];

    # Mail links, saved mails and calendar files.
    xdg.mimeApps.defaultApplications = lib.genAttrs handles (_: "betterbird.desktop");
  };
}
