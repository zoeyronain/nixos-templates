# Waterfox from the waterfox-flake input (not in nixpkgs). The profile lives in
# ~/.waterfox, linked by desktop/waterfox.nix.
{inputs, ...}: {
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [
      inputs.waterfox.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };
}
