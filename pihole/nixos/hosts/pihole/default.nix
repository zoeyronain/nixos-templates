{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/pihole.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "pihole";

  environment.systemPackages = with pkgs; [
    dig # test the server: dig @127.0.0.1 example.com
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
