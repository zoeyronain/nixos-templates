{...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/postgres.nix
    ../../modules/standby.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "postgres";

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
