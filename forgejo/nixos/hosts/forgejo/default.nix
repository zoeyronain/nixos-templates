{...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/backup.nix
    ../../modules/standby.nix
    ../../modules/forgejo.nix
    ../../modules/runner.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "forgejo";

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
