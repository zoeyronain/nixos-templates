{...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../../../common/modules/authentik-agent.nix
    ../../modules/builder.nix
  ];

  networking.hostName = "builder";

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
