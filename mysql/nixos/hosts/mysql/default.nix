{...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/mysql.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "mysql";

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
