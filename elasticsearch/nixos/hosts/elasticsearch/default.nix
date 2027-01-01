{...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/elasticsearch.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "elasticsearch";

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
