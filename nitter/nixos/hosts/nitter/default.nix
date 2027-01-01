{...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/nitter.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "nitter";

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
