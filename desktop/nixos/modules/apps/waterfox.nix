# Waterfox from the waterfox-flake input (not in nixpkgs). The profile lives in
# ~/.waterfox, linked by desktop/waterfox.nix.
#
# The flake is stuck on an old release (6.7.1.1 = Firefox 153.1), and a browser
# refuses a profile last used by a newer one (CachyOS runs 6.7.9+). So the
# version and tarball are pinned here. Bump both together (hash:
# `nix store prefetch-file <url>`), and keep it >= the version that last wrote the profile.
{inputs, ...}: {
  flake.modules.homeManager.desktop = {pkgs, ...}: let
    version = "6.7.10";
  in {
    # Default browser: web links, html files and the browser handlers (xdg-open, xdg-settings).
    xdg.mimeApps = {
      enable = true;
      defaultApplications = {
        "text/html" = "waterfox.desktop";
        "x-scheme-handler/http" = "waterfox.desktop";
        "x-scheme-handler/https" = "waterfox.desktop";
        "x-scheme-handler/about" = "waterfox.desktop";
        "x-scheme-handler/unknown" = "waterfox.desktop";
      };
    };

    home.packages = [
      (inputs.waterfox.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
        inherit version;
        # The install path changes with every version, and Firefox keys its default
        # profile on that path (installs.ini), so each update would start a new empty
        # profile. Legacy mode uses profiles.ini's Default=1 instead (the shared one).
        postFixup =
          (old.postFixup or "")
          + ''
            # Refuse to start when ~/.waterfox does not resolve (a link into the CachyOS home
            # that is not mounted, e.g. in the KVM test VM): Waterfox would otherwise create a fresh
            # profile through the dangling link, which is how the real one was lost.
            wrapProgram $out/bin/waterfox --set MOZ_LEGACY_PROFILES 1 \
              --run 'if [ ! -d "$HOME/.waterfox/" ]; then echo "waterfox: ~/.waterfox does not resolve (link target not mounted); not starting" >&2; exit 1; fi'
          '';
        src = pkgs.fetchurl {
          url = "https://cdn.waterfox.com/waterfox/releases/${version}/Linux_x86_64/waterfox-${version}.tar.bz2";
          hash = "sha256-4isA7CxStT2NgnkUcqDn02yC7o74j3qmwRJXdFOqrrc=";
        };
      }))
    ];
  };
}
