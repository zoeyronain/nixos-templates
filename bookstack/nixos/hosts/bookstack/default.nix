{...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/backup.nix
    ../../modules/bookstack.nix
    ../../../../common/modules/authentik-agent.nix
    ../../modules/docs-sync.nix
    ../../modules/standby.nix
  ];

  networking.hostName = "bookstack";

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
