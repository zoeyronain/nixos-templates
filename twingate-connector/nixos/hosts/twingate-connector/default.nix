{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/twingate-connector.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "twingate-connector";

  environment.systemPackages = with pkgs; [
    dig # check what the connector resolves
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
