{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/nextcloud.nix
    ../../../../common/modules/authentik-agent.nix
    ../../modules/collabora.nix
  ];

  networking.hostName = "nextcloud";

  environment.systemPackages = with pkgs; [
    sqlite
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
