# Host "desktop": picks aspects. Other files in this folder add to the same
# `configurations.nixos.desktop.module` (disk layout, hardware).
{config, ...}: let
  aspects = config.flake.modules.nixos;
in {
  configurations.nixos.desktop.module = _: {
    imports = with aspects; [
      base
      secureboot
      desktop
      amdgpu
      ryzen-smu
      nvidia
      vfio
      uhwmon
      gpu-unlock
      gaming
      dev
      # CachyOS is gone (replaced on 2026-12-19). Remove `standalone` only to go back
      # to the dual-boot setup (see README "Without CachyOS").
      standalone
    ];

    nixpkgs.hostPlatform = "x86_64-linux";
    # Same name the CachyOS install had. The flake host stays `desktop` (nrs/nrb build
    # `#desktop`, checks and docs use it).
    networking.hostName = "PupTop";

    # The network has no IPv6, but DNS still returns AAAA records: clients that try them
    # first (the Claude CLI, Steam's bootstrap) fail with "Network is unreachable"
    # instead of falling back. Turn IPv6 off and make resolution prefer IPv4.
    networking.enableIPv6 = false;
    environment.etc."gai.conf".text = ''
      precedence ::ffff:0:0/96 100
    '';

    # Release of the first install. Don't bump on upgrades.
    system.stateVersion = "26.05";
  };
}
