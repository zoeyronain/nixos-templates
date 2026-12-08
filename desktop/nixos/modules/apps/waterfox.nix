# Waterfox from the waterfox-flake input (not in nixpkgs). The profile lives in
# ~/.waterfox, linked by desktop/waterfox.nix.
#
# The flake is stuck on an old release (6.7.1.1 = Firefox 153.1), and a browser
# refuses a profile last used by a newer one (CachyOS runs 6.7.9+). So the
# version and tarball are pinned here. Bump both together (hash:
# `nix store prefetch-file <url>`), and keep it >= what CachyOS runs.
{inputs, ...}: {
  flake.modules.homeManager.desktop = {pkgs, ...}: let
    version = "6.7.10";
  in {
    home.packages = [
      (inputs.waterfox.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs {
        inherit version;
        src = pkgs.fetchurl {
          url = "https://cdn.waterfox.com/waterfox/releases/${version}/Linux_x86_64/waterfox-${version}.tar.bz2";
          hash = "sha256-4isA7CxStT2NgnkUcqDn02yC7o74j3qmwRJXdFOqrrc=";
        };
      })
    ];
  };
}
